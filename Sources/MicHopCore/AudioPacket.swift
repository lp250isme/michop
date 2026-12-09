import CryptoKit
import Foundation

public enum PacketType: UInt8, Sendable {
    case audioFrame = 1
    case heartbeat = 2
}

/// Why an incoming datagram was dropped. Never thrown on the send path.
public enum PacketError: Error, Equatable, Sendable {
    /// Not a MicHop packet, truncated, or an unknown packet type.
    case malformed
    /// Peer runs MicBridge (v1, unencrypted) or another older protocol.
    case peerTooOld(version: UInt8)
    /// Peer runs a newer protocol than this build understands.
    case peerTooNew(version: UInt8)
    /// Wrong shared secret, or ciphertext / header was tampered with.
    case authenticationFailed

    /// Menu bar wording for version mismatches; nil for errors users cannot act on.
    public var userMessage: String? {
        switch self {
        case .peerTooOld: return "對端版本過舊，請更新至 MicHop"
        case .peerTooNew: return "對端版本較新，請更新本機 MicHop"
        case .malformed, .authenticationFailed: return nil
        }
    }
}

/// ChaCha20-Poly1305 key derived once from the shared secret (HKDF-SHA256) and reused for every packet.
public struct PacketKey: Sendable {
    let key: SymmetricKey

    public init(secret: String) {
        key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(secret.utf8)),
            salt: Data("MicHop packet v2".utf8),
            info: Data("MicHop ChaCha20-Poly1305 audio key".utf8),
            outputByteCount: 32
        )
    }
}

/// Wire format v2 (all integers big-endian):
///
///     0..<4   magic "MICB"         ┐
///     4       version = 2          │ header = AEAD associated data
///     5       packet type          │
///     6..<10  sessionID (UInt32)   │ ┐ nonce = sessionID || sequence
///     10..<18 sequence  (UInt64)   ┘ ┘
///     18...   ChaCha20-Poly1305 ciphertext (Int16 LE PCM) + 16-byte tag
///
/// The magic stays "MICB" so a v1 MicBridge peer is still recognised and reported as outdated.
public struct AudioPacket: Equatable, Sendable {
    public static let magic: [UInt8] = [0x4D, 0x49, 0x43, 0x42] // "MICB"
    public static let version: UInt8 = 2
    public static let headerSize = 18
    public static let tagSize = 16
    public static let targetSampleRate: Double = 48_000
    public static let frameSamples = 480 // 10 ms @ 48 kHz

    public let type: PacketType
    public let sessionID: UInt32
    public let sequence: UInt64
    public let samples: [Int16]

    public init(type: PacketType, sessionID: UInt32, sequence: UInt64, samples: [Int16] = []) {
        self.type = type
        self.sessionID = sessionID
        self.sequence = sequence
        self.samples = samples
    }

    /// Random per-launch session ID. With a sequence that only goes up inside a launch,
    /// (sessionID, sequence) never repeats a nonce under one key.
    public static func randomSessionID() -> UInt32 {
        UInt32.random(in: .min ... .max)
    }

    public func encode(using key: PacketKey) throws -> Data {
        var header = Data(Self.magic)
        header.append(Self.version)
        header.append(type.rawValue)
        withUnsafeBytes(of: sessionID.bigEndian) { header.append(contentsOf: $0) }
        withUnsafeBytes(of: sequence.bigEndian) { header.append(contentsOf: $0) }

        var plaintext = Data(count: samples.count * 2)
        plaintext.withUnsafeMutableBytes { raw in
            for (i, sample) in samples.enumerated() {
                raw.storeBytes(of: sample.littleEndian, toByteOffset: i * 2, as: Int16.self)
            }
        }

        let nonce = try ChaChaPoly.Nonce(data: header[6..<18])
        let box = try ChaChaPoly.seal(plaintext, using: key.key, nonce: nonce, authenticating: header)
        header.append(box.ciphertext)
        header.append(box.tag)
        return header
    }

    public static func decode(_ input: Data, using key: PacketKey) throws(PacketError) -> AudioPacket {
        let data = input.startIndex == 0 ? input : Data(input)
        guard data.count >= 5, Array(data[0..<4]) == magic else { throw .malformed }

        let ver = data[4]
        if ver < version { throw .peerTooOld(version: ver) }
        if ver > version { throw .peerTooNew(version: ver) }

        guard data.count >= headerSize + tagSize, let type = PacketType(rawValue: data[5]) else {
            throw .malformed
        }

        let header = data[0..<headerSize]
        let plaintext: Data
        do {
            let box = try ChaChaPoly.SealedBox(
                nonce: ChaChaPoly.Nonce(data: data[6..<18]),
                ciphertext: data[headerSize..<(data.count - tagSize)],
                tag: data[(data.count - tagSize)...]
            )
            plaintext = try ChaChaPoly.open(box, using: key.key, authenticating: header)
        } catch {
            throw .authenticationFailed
        }
        // Authenticated, so an odd length can only come from a buggy sender.
        guard plaintext.count % 2 == 0 else { throw .malformed }

        let sessionID = data[6..<10].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let sequence = data[10..<18].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let samples = plaintext.withUnsafeBytes { raw in
            (0..<(plaintext.count / 2)).map {
                Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self))
            }
        }
        return AudioPacket(type: type, sessionID: sessionID, sequence: sequence, samples: samples)
    }

    public static func floatToInt16(_ samples: [Float]) -> [Int16] {
        samples.map { sample in
            let clamped = max(-1.0, min(1.0, sample))
            return Int16(clamped * Float(Int16.max))
        }
    }

    public static func int16ToFloat(_ samples: [Int16]) -> [Float] {
        let scale = 1.0 / Float(Int16.max)
        return samples.map { Float($0) * scale }
    }

    public static func rmsDB(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return -60.0 }
        var sumSquares: Float = 0
        for s in samples {
            sumSquares += s * s
        }
        let rms = sqrt(sumSquares / Float(samples.count))
        guard rms > 1e-6 else { return -60.0 }
        let db = 20.0 * log10(rms)
        return max(-60.0, min(0.0, db))
    }

    /// Applies digital gain (0...BridgeConfig.maxGainDB dB) with a soft-knee limiter above 0.75 to prevent harsh clipping.
    public static func applyGain(_ samples: [Float], gainDB: Double) -> [Float] {
        let clampedDB = min(BridgeConfig.maxGainDB, max(0.0, gainDB))
        guard clampedDB > 0.01, !samples.isEmpty else { return samples }

        let linearGain = Float(pow(10.0, clampedDB / 20.0))
        let threshold: Float = 0.75
        let headroom: Float = 0.23

        return samples.map { sample in
            let boosted = sample * linearGain
            let absVal = abs(boosted)
            if absVal <= threshold {
                return boosted
            }
            let limited = threshold + headroom * tanh((absVal - threshold) / headroom)
            return boosted >= 0 ? limited : -limited
        }
    }
}
