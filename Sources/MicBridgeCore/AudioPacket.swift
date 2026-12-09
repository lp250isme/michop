import CryptoKit
import Foundation

public enum PacketType: UInt8, Sendable {
    case audioFrame = 1
    case heartbeat = 2
}

public struct AudioPacket: Equatable, Sendable {
    public static let magic: [UInt8] = [0x4D, 0x49, 0x43, 0x42] // "MICB"
    public static let version: UInt8 = 1
    public static let headerSize = 16
    public static let targetSampleRate: Double = 48_000
    public static let frameSamples = 480 // 10 ms @ 48 kHz

    public let type: PacketType
    public let sequence: UInt32
    public let samples: [Int16]

    public init(type: PacketType, sequence: UInt32, samples: [Int16] = []) {
        self.type = type
        self.sequence = sequence
        self.samples = samples
    }

    public static func computeTag(headerPrefix: ArraySlice<UInt8>, secret: String) -> [UInt8] {
        var hasher = SHA256()
        hasher.update(data: Data(secret.utf8))
        hasher.update(data: Data(headerPrefix))
        let digest = hasher.finalize()
        return Array(digest.prefix(4))
    }

    public func encode(secret: String) -> Data {
        let count = UInt16(min(samples.count, Int(UInt16.max)))
        var buffer = [UInt8](repeating: 0, count: Self.headerSize + Int(count) * 2)

        buffer[0] = Self.magic[0]
        buffer[1] = Self.magic[1]
        buffer[2] = Self.magic[2]
        buffer[3] = Self.magic[3]
        buffer[4] = Self.version
        buffer[5] = type.rawValue
        buffer[6] = UInt8((count >> 8) & 0xFF)
        buffer[7] = UInt8(count & 0xFF)
        buffer[8] = UInt8((sequence >> 24) & 0xFF)
        buffer[9] = UInt8((sequence >> 16) & 0xFF)
        buffer[10] = UInt8((sequence >> 8) & 0xFF)
        buffer[11] = UInt8(sequence & 0xFF)

        let tag = Self.computeTag(headerPrefix: buffer[0..<12], secret: secret)
        buffer[12] = tag[0]
        buffer[13] = tag[1]
        buffer[14] = tag[2]
        buffer[15] = tag[3]

        for i in 0..<Int(count) {
            let s = UInt16(bitPattern: samples[i])
            buffer[Self.headerSize + i * 2] = UInt8(s & 0xFF)
            buffer[Self.headerSize + i * 2 + 1] = UInt8((s >> 8) & 0xFF)
        }

        return Data(buffer)
    }

    public static func decode(_ data: Data, secret: String) -> AudioPacket? {
        guard data.count >= headerSize else { return nil }
        let bytes = [UInt8](data)

        guard bytes[0] == magic[0],
              bytes[1] == magic[1],
              bytes[2] == magic[2],
              bytes[3] == magic[3],
              bytes[4] == version,
              let type = PacketType(rawValue: bytes[5])
        else {
            return nil
        }

        let expectedTag = computeTag(headerPrefix: bytes[0..<12], secret: secret)
        guard bytes[12] == expectedTag[0],
              bytes[13] == expectedTag[1],
              bytes[14] == expectedTag[2],
              bytes[15] == expectedTag[3]
        else {
            return nil
        }

        let count = Int((UInt16(bytes[6]) << 8) | UInt16(bytes[7]))
        let expectedLength = headerSize + count * 2
        guard bytes.count == expectedLength else { return nil }

        let seq = (UInt32(bytes[8]) << 24)
            | (UInt32(bytes[9]) << 16)
            | (UInt32(bytes[10]) << 8)
            | UInt32(bytes[11])

        var samples = [Int16]()
        samples.reserveCapacity(count)
        for i in 0..<count {
            let lo = UInt16(bytes[headerSize + i * 2])
            let hi = UInt16(bytes[headerSize + i * 2 + 1])
            samples.append(Int16(bitPattern: (hi << 8) | lo))
        }

        return AudioPacket(type: type, sequence: seq, samples: samples)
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

    /// Applies digital gain (0...24 dB) with a soft-knee limiter above 0.75 to prevent harsh clipping.
    public static func applyGain(_ samples: [Float], gainDB: Double) -> [Float] {
        let clampedDB = min(24.0, max(0.0, gainDB))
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
