import Foundation
import MicBridgeCore
import Network
import os

final class UDPTransport: @unchecked Sendable {
    private struct MetricsState {
        var txPackets: UInt64 = 0
        var rxPackets: UInt64 = 0
        var rxAudioPackets: UInt64 = 0
        var lastPeerContact: Date?
        var lastAudioReceived: Date?
        var sequence: UInt32 = 0
        var secret: String = ""
        var lastError: String?
    }

    private let queue = DispatchQueue(label: "me.kv.mic-bridge.udp", qos: .userInteractive)
    private let metrics = OSAllocatedUnfairLock(initialState: MetricsState())

    private var listener: NWListener?
    private var connection: NWConnection?
    private var currentPort: UInt16 = 0
    private var currentPeerHost: String = ""

    var onAudioSamples: (([Float]) -> Void)?

    struct Snapshot: Sendable {
        let txPackets: UInt64
        let rxPackets: UInt64
        let rxAudioPackets: UInt64
        let lastPeerContact: Date?
        let lastAudioReceived: Date?
        let lastError: String?
    }

    func snapshot() -> Snapshot {
        metrics.withLock {
            Snapshot(
                txPackets: $0.txPackets,
                rxPackets: $0.rxPackets,
                rxAudioPackets: $0.rxAudioPackets,
                lastPeerContact: $0.lastPeerContact,
                lastAudioReceived: $0.lastAudioReceived,
                lastError: $0.lastError
            )
        }
    }

    func configure(peerHost: String, port: UInt16, secret: String) {
        metrics.withLock {
            $0.secret = secret
            $0.lastError = nil
        }

        queue.async { [weak self] in
            guard let self else { return }
            if self.currentPort != port || self.listener == nil {
                self.startListener(port: port)
            }
            if self.currentPeerHost != peerHost || self.currentPort != port || self.connection == nil {
                self.startSender(peerHost: peerHost, port: port)
            }
            self.currentPort = port
            self.currentPeerHost = peerHost
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
            self?.connection?.cancel()
            self?.connection = nil
            self?.currentPort = 0
            self?.currentPeerHost = ""
        }
    }

    func sendAudioFrame(_ samples: [Float]) {
        let (seq, secret) = metrics.withLock { state -> (UInt32, String) in
            state.sequence &+= 1
            return (state.sequence, state.secret)
        }
        guard !secret.isEmpty else { return }
        let int16 = AudioPacket.floatToInt16(samples)
        let data = AudioPacket(type: .audioFrame, sequence: seq, samples: int16).encode(secret: secret)
        sendRaw(data)
    }

    func sendHeartbeat() {
        let (seq, secret) = metrics.withLock { state -> (UInt32, String) in
            state.sequence &+= 1
            return (state.sequence, state.secret)
        }
        guard !secret.isEmpty else { return }
        let data = AudioPacket(type: .heartbeat, sequence: seq).encode(secret: secret)
        sendRaw(data)
    }

    private func sendRaw(_ data: Data) {
        queue.async { [weak self] in
            guard let self, let conn = self.connection, conn.state == .ready else { return }
            conn.send(content: data, completion: .contentProcessed { [weak self] error in
                if let error {
                    self?.metrics.withLock { $0.lastError = "傳送失敗：\(error.localizedDescription)" }
                } else {
                    self?.metrics.withLock { $0.txPackets += 1 }
                }
            })
        }
    }

    private func startListener(port: UInt16) {
        listener?.cancel()
        listener = nil

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            metrics.withLock { $0.lastError = "無效連接埠：\(port)" }
            return
        }

        do {
            let params = NWParameters.udp
            params.allowLocalEndpointReuse = true
            let newListener = try NWListener(using: params, on: nwPort)
            newListener.stateUpdateHandler = { [weak self] state in
                if case .failed(let err) = state {
                    self?.metrics.withLock { $0.lastError = "監聽失敗：\(err.localizedDescription)" }
                }
            }
            newListener.newConnectionHandler = { [weak self] incoming in
                self?.handleIncomingConnection(incoming)
            }
            newListener.start(queue: queue)
            listener = newListener
        } catch {
            metrics.withLock { $0.lastError = "無法監聽 UDP \(port)：\(error.localizedDescription)" }
        }
    }

    private func handleIncomingConnection(_ incoming: NWConnection) {
        incoming.start(queue: queue)
        receiveLoop(on: incoming)
    }

    private func receiveLoop(on conn: NWConnection) {
        conn.receiveMessage { [weak self] content, _, _, error in
            guard let self else { return }
            if let data = content, !data.isEmpty {
                let secret = self.metrics.withLock { $0.secret }
                if let packet = AudioPacket.decode(data, secret: secret) {
                    let now = Date()
                    self.metrics.withLock { state in
                        state.rxPackets += 1
                        state.lastPeerContact = now
                        if packet.type == .audioFrame {
                            state.rxAudioPackets += 1
                            state.lastAudioReceived = now
                        }
                    }
                    if packet.type == .audioFrame && !packet.samples.isEmpty {
                        let floats = AudioPacket.int16ToFloat(packet.samples)
                        self.onAudioSamples?(floats)
                    }
                }
            }
            if error == nil {
                self.receiveLoop(on: conn)
            } else {
                conn.cancel()
            }
        }
    }

    private func startSender(peerHost: String, port: UInt16) {
        connection?.cancel()
        connection = nil

        let trimmed = peerHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let nwPort = NWEndpoint.Port(rawValue: port) else { return }

        let conn = NWConnection(host: NWEndpoint.Host(trimmed), port: nwPort, using: .udp)
        conn.stateUpdateHandler = { [weak self] state in
            if case .failed(let err) = state {
                self?.metrics.withLock { $0.lastError = "連線對端失敗：\(err.localizedDescription)" }
            }
        }
        conn.start(queue: queue)
        connection = conn
    }
}
