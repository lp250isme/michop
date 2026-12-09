import AppKit
import AVFoundation
import Foundation
import MicHopCore
import Observation
import os
import ServiceManagement

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case available(UpdateCandidate)
    case installing
    case failed(String)
}

@MainActor
@Observable
final class BridgeController {
    var config: BridgeConfig
    var role: BridgeRole = .standby
    var sourceMic: AudioDeviceInfo?
    var virtualOutput: AudioDeviceInfo?
    var availableInputNames: [String] = []

    var peerConnected: Bool = false
    var txPacketsPerSec: Int = 0
    var rxPacketsPerSec: Int = 0
    var levelDB: Float = -60.0
    var lastError: String?
    var peerVersionWarning: String?
    var micPermissionStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    var launchAtLogin: Bool = false
    var updateStatus: UpdateStatus = .idle
    let appVersion: String = AppUpdater.currentVersion()

    private let transport = UDPTransport()
    private let ringBuffer = AudioRingBuffer()
    private let deviceWatcher = CoreAudioDeviceWatcher()
    private let inputMonitor = CoreAudioInputActivityMonitor()
    private var capturer: HALInputCapturer?
    private var player: HALOutputPlayer?

    private let latestLevelLock = OSAllocatedUnfairLock<Float>(initialState: -60.0)
    private let feedLocalLock = OSAllocatedUnfairLock<Bool>(initialState: true)
    private let isSenderLock = OSAllocatedUnfairLock<Bool>(initialState: false)
    private let gainDBLock = OSAllocatedUnfairLock<Double>(initialState: 0.0)

    private var heartbeatTimer: Timer?
    private var meterTimer: Timer?
    private var rescanWorkItem: DispatchWorkItem?
    private var prevTxCount: UInt64 = 0
    private var prevRxCount: UInt64 = 0
    private var activeInputDeviceID: AudioDeviceID?
    private var activeOutputDeviceID: AudioDeviceID?

    init() {
        let loaded = ConfigStore.load()
        self.config = loaded
        self.feedLocalLock.withLock { $0 = loaded.feedLocalVirtualDevice }
        self.gainDBLock.withLock { $0 = loaded.gainDB }
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)

        setupAudioCallbacks()
        requestMicPermissionIfNeeded()
        startTimers()
        deviceWatcher.start { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleRescan()
            }
        }
        applyConfigAndRefresh()
        promptLaunchAtLoginIfFirstRun()
        scheduleSilentUpdateCheck()
    }

    var menuBarSymbol: String {
        if peerVersionWarning != nil { return "exclamationmark.triangle.fill" }
        switch role {
        case .sender:
            return peerConnected ? "waveform.circle.fill" : "mic.fill"
        case .receiver:
            return "antenna.radiowaves.left.and.right"
        case .standby:
            return "mic"
        case .paused:
            return "pause.circle"
        case .missingVirtualDevice:
            return "exclamationmark.triangle"
        }
    }

    var roleTitle: String {
        switch role {
        case .sender: return "發送端"
        case .receiver: return "接收端"
        case .standby: return "待機中"
        case .paused: return "已暫停"
        case .missingVirtualDevice: return "缺少虛擬音訊"
        }
    }

    var statusSummary: String {
        switch role {
        case .sender:
            if config.trimmedPeerHost.isEmpty {
                return "本機收音中（未設定對端 IP）"
            }
            return peerConnected ? "正在串流給對端 Mac" : "本機收音中 · 等待對端上線"
        case .receiver:
            return "正在接收對端麥克風訊號"
        case .standby:
            return config.trimmedPeerHost.isEmpty ? "請先填入對端 Tailscale IP" : "等待對端插上麥克風"
        case .paused:
            return "音訊橋接已暫停"
        case .missingVirtualDevice:
            return "未偵測到 \(config.virtualDeviceKeyword)"
        }
    }

    func setPopoverVisible(_ visible: Bool) {
        meterTimer?.invalidate()
        meterTimer = nil
        if visible {
            meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshLevelOnly()
                }
            }
        }
    }

    func toggleEnabled() {
        config.enabled.toggle()
        saveConfig()
        applyConfigAndRefresh()
    }

    func saveAndApply(_ updated: BridgeConfig) {
        config = updated
        feedLocalLock.withLock { $0 = updated.feedLocalVirtualDevice }
        gainDBLock.withLock { $0 = updated.gainDB }
        saveConfig()
        applyConfigAndRefresh()
    }

    func setGainDB(_ newValue: Double) {
        let clamped = min(BridgeConfig.maxGainDB, max(0.0, (newValue * 2).rounded() / 2))
        config.gainDB = clamped
        gainDBLock.withLock { $0 = clamped }
        saveConfig()
    }

    func rescanNow() {
        refreshDevicesAndPipeline(forceRestart: true)
    }

    func toggleLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            lastError = "登入啟動設定失敗：\(error.localizedDescription)"
        }
    }

    private func promptLaunchAtLoginIfFirstRun() {
        let key = "hasPromptedLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key), !launchAtLogin else { return }
        UserDefaults.standard.set(true, forKey: key)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, !self.launchAtLogin else { return }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "開機自動啟動 MicHop？"
            alert.informativeText = "開啟後每次登入 macOS 就會自動在選單列常駐，兩台 Mac 隨時自動連線。你之後也可以隨時在設定裡更改。"
            alert.addButton(withTitle: "開啟登入時啟動")
            alert.addButton(withTitle: "先不要")
            if alert.runModal() == .alertFirstButtonReturn {
                self.toggleLaunchAtLogin()
            }
        }
    }

    func openMicrophonePrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    func copyBlackHoleInstallCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("brew install --cask blackhole-2ch && sudo killall coreaudiod", forType: .string)
    }

    func quit() {
        capturer?.stop()
        player?.stop()
        transport.stop()
        deviceWatcher.stop()
        inputMonitor.stop()
        NSApplication.shared.terminate(nil)
    }

    func checkForUpdates(silent: Bool = false) {
        if case .installing = updateStatus { return }
        if !silent {
            updateStatus = .checking
        }
        Task { [weak self] in
            do {
                let candidate = try await AppUpdater.checkForUpdates()
                await MainActor.run {
                    guard let self else { return }
                    if let candidate {
                        self.updateStatus = .available(candidate)
                    } else if !silent {
                        self.updateStatus = .upToDate
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                            if self?.updateStatus == .upToDate {
                                self?.updateStatus = .idle
                            }
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    if !silent {
                        self?.updateStatus = .failed(error.localizedDescription)
                    }
                }
            }
        }
    }

    func installAvailableUpdate() {
        guard case .available(let candidate) = updateStatus else { return }
        updateStatus = .installing
        Task { [weak self] in
            do {
                try await AppUpdater.downloadAndInstall(candidate)
            } catch {
                await MainActor.run {
                    self?.updateStatus = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func scheduleSilentUpdateCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            self?.checkForUpdates(silent: true)
        }
    }

    // MARK: - Private

    private func setupAudioCallbacks() {
        transport.onAudioSamples = { [weak self] samples in
            guard let self else { return }
            let isSender = self.isSenderLock.withLock { $0 }
            guard !isSender else { return }
            self.ringBuffer.write(samples)
            let db = AudioPacket.rmsDB(of: samples)
            self.latestLevelLock.withLock { $0 = db }
        }

        capturer = HALInputCapturer { [weak self] frame in
            guard let self else { return }
            let gainDB = self.gainDBLock.withLock { $0 }
            let processed = AudioPacket.applyGain(frame, gainDB: gainDB)
            self.transport.sendAudioFrame(processed)
            let feedLocal = self.feedLocalLock.withLock { $0 }
            if feedLocal {
                self.ringBuffer.write(processed)
            }
            let db = AudioPacket.rmsDB(of: processed)
            self.latestLevelLock.withLock { $0 = db }
        }

        player = HALOutputPlayer(ringBuffer: ringBuffer)
    }

    private func requestMicPermissionIfNeeded() {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        micPermissionStatus = status
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor [weak self] in
                    self?.micPermissionStatus = granted ? .authorized : .denied
                    self?.refreshDevicesAndPipeline(forceRestart: true)
                }
            }
        }
    }

    private func startTimers() {
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickOneSecond()
            }
        }
    }

    private func scheduleRescan() {
        rescanWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshDevicesAndPipeline(forceRestart: false)
            }
        }
        rescanWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
    }

    private func applyConfigAndRefresh() {
        if config.enabled {
            transport.configure(
                peerHost: config.trimmedPeerHost,
                port: config.port,
                secret: config.trimmedSecret
            )
            if config.onDemandVirtualOutput {
                player?.setOutputGateOpen(false)
                let targetPlayer = player
                inputMonitor.start { [weak targetPlayer] open in
                    targetPlayer?.setOutputGateOpen(open)
                }
            } else {
                inputMonitor.stop()
                player?.setOutputGateOpen(true)
            }
        } else {
            transport.stop()
            inputMonitor.stop()
            player?.setOutputGateOpen(false)
        }
        refreshDevicesAndPipeline(forceRestart: true)
    }

    private func refreshDevicesAndPipeline(forceRestart: Bool) {
        let devices = CoreAudioDeviceEnumerator.listDevices()
        availableInputNames = devices.filter { $0.inputChannels > 0 }.map(\.name)
        sourceMic = AudioDeviceMatcher.findSourceMic(in: devices, keyword: config.micNameKeyword)
        virtualOutput = AudioDeviceMatcher.findVirtualOutput(in: devices, keyword: config.virtualDeviceKeyword)

        let snap = transport.snapshot()
        let receivingAudio = snap.lastAudioReceived.map { Date().timeIntervalSince($0) < 1.5 } ?? false

        role = AudioDeviceMatcher.resolveRole(
            enabled: config.enabled,
            sourceMic: sourceMic,
            virtualOutput: virtualOutput,
            receivingFromPeer: receivingAudio
        )

        guard config.enabled else {
            stopAudioUnits()
            isSenderLock.withLock { $0 = false }
            latestLevelLock.withLock { $0 = -60.0 }
            levelDB = -60.0
            return
        }

        lastError = nil

        // Manage output player to BlackHole 2ch
        let shouldRunOutput = (virtualOutput != nil) && (sourceMic == nil || config.feedLocalVirtualDevice)
        if shouldRunOutput, let outDev = virtualOutput {
            if forceRestart || activeOutputDeviceID != outDev.id {
                do {
                    try player?.start(deviceID: outDev.id)
                    activeOutputDeviceID = outDev.id
                } catch {
                    lastError = "無法啟動虛擬通道：\(error.localizedDescription)"
                    activeOutputDeviceID = nil
                }
            }
        } else {
            player?.stop()
            activeOutputDeviceID = nil
        }

        // Manage input capturer from BOYA mic
        if let mic = sourceMic {
            isSenderLock.withLock { $0 = true }
            if micPermissionStatus == .authorized {
                if forceRestart || activeInputDeviceID != mic.id {
                    do {
                        try capturer?.start(deviceID: mic.id)
                        activeInputDeviceID = mic.id
                    } catch {
                        lastError = "無法開啟麥克風：\(error.localizedDescription)"
                        activeInputDeviceID = nil
                    }
                }
            } else {
                capturer?.stop()
                activeInputDeviceID = nil
            }
        } else {
            isSenderLock.withLock { $0 = false }
            capturer?.stop()
            activeInputDeviceID = nil
        }
    }

    private func stopAudioUnits() {
        capturer?.stop()
        player?.stop()
        activeInputDeviceID = nil
        activeOutputDeviceID = nil
    }

    private func tickOneSecond() {
        if config.enabled && !config.trimmedPeerHost.isEmpty {
            transport.sendHeartbeat()
        }

        let snap = transport.snapshot()
        txPacketsPerSec = Int(snap.txPackets &- prevTxCount)
        rxPacketsPerSec = Int(snap.rxPackets &- prevRxCount)
        prevTxCount = snap.txPackets
        prevRxCount = snap.rxPackets

        let now = Date()
        peerConnected = snap.lastPeerContact.map { now.timeIntervalSince($0) < 3.5 } ?? false
        let receivingAudio = snap.lastAudioReceived.map { now.timeIntervalSince($0) < 1.5 } ?? false

        peerVersionWarning = snap.peerVersionWarning

        if let transportErr = snap.lastError, lastError == nil {
            lastError = transportErr
        }

        role = AudioDeviceMatcher.resolveRole(
            enabled: config.enabled,
            sourceMic: sourceMic,
            virtualOutput: virtualOutput,
            receivingFromPeer: receivingAudio
        )

        if role == .standby || role == .paused || role == .missingVirtualDevice {
            latestLevelLock.withLock { $0 = -60.0 }
            levelDB = -60.0
        }
    }

    private func refreshLevelOnly() {
        let target = latestLevelLock.withLock { $0 }
        // Gentle decay so meter drops smoothly when audio stops
        if target < levelDB {
            levelDB = max(target, levelDB - 4.0)
        } else {
            levelDB = target
        }
    }

    private func saveConfig() {
        try? ConfigStore.save(config)
    }
}
