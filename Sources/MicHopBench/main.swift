// Reproducible codec benchmark: v1 (SHA-256 tag, plaintext) vs v2 (HKDF + ChaCha20-Poly1305).
//
//     swift run -c release MicHopBench           # both codecs, latency table
//     swift run -c release MicHopBench v1        # one codec only, for a clean RSS reading
//     swift run -c release MicHopBench v2
//
// CPU% is the share of one core the codec needs at the real stream rate:
// 100 packets/s sent + 100 packets/s received (10 ms frames, 48 kHz mono Int16).
import CryptoKit
import Darwin
import Foundation
import MicHopCore

/// MicBridge v0.4.0 wire format, copied verbatim as the "before encryption" baseline.
enum LegacyV1 {
    static func tag(_ header: ArraySlice<UInt8>, _ secret: String) -> [UInt8] {
        var h = SHA256()
        h.update(data: Data(secret.utf8))
        h.update(data: Data(header))
        return Array(h.finalize().prefix(4))
    }

    static func encode(sequence: UInt32, samples: [Int16], secret: String) -> Data {
        let count = UInt16(samples.count)
        var b = [UInt8](repeating: 0, count: 16 + Int(count) * 2)
        b[0] = 0x4D; b[1] = 0x49; b[2] = 0x43; b[3] = 0x42; b[4] = 1; b[5] = 1
        b[6] = UInt8(count >> 8); b[7] = UInt8(count & 0xFF)
        b[8] = UInt8(sequence >> 24); b[9] = UInt8((sequence >> 16) & 0xFF)
        b[10] = UInt8((sequence >> 8) & 0xFF); b[11] = UInt8(sequence & 0xFF)
        let t = tag(b[0..<12], secret)
        b[12] = t[0]; b[13] = t[1]; b[14] = t[2]; b[15] = t[3]
        for i in 0..<Int(count) {
            let s = UInt16(bitPattern: samples[i])
            b[16 + i * 2] = UInt8(s & 0xFF)
            b[17 + i * 2] = UInt8(s >> 8)
        }
        return Data(b)
    }

    static func decode(_ data: Data, secret: String) -> [Int16]? {
        let b = [UInt8](data)
        guard b.count >= 16, b[4] == 1 else { return nil }
        let t = tag(b[0..<12], secret)
        guard b[12] == t[0], b[13] == t[1], b[14] == t[2], b[15] == t[3] else { return nil }
        let count = Int(UInt16(b[6]) << 8 | UInt16(b[7]))
        guard b.count == 16 + count * 2 else { return nil }
        return (0..<count).map { Int16(bitPattern: UInt16(b[17 + $0 * 2]) << 8 | UInt16(b[16 + $0 * 2])) }
    }
}

func residentMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
}

func cpuSeconds() -> Double {
    var u = rusage()
    getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
}

/// Median of `rounds` runs of `iterations` calls, in nanoseconds per call.
func measure(iterations: Int = 20_000, rounds: Int = 7, _ body: (Int) -> Void) -> Double {
    for i in 0..<2_000 { body(i) } // warm-up
    var results: [Double] = []
    for _ in 0..<rounds {
        let start = DispatchTime.now().uptimeNanoseconds
        for i in 0..<iterations { body(i) }
        results.append(Double(DispatchTime.now().uptimeNanoseconds - start) / Double(iterations))
    }
    return results.sorted()[rounds / 2]
}

struct Row { let name: String; let encodeNs: Double; let decodeNs: Double; let bytes: Int }

let secret = "benchmark-shared-secret"
// 10 ms of a 440 Hz tone at -6 dBFS: realistic, deterministic payload.
let frame: [Int16] = (0..<AudioPacket.frameSamples).map {
    Int16(16_000 * sin(2 * Double.pi * 440 * Double($0) / AudioPacket.targetSampleRate))
}
var sink = 0 // keeps the optimiser from deleting the work

@MainActor func benchV1() -> Row {
    let sample = LegacyV1.encode(sequence: 1, samples: frame, secret: secret)
    let enc = measure { sink &+= LegacyV1.encode(sequence: UInt32(truncatingIfNeeded: $0), samples: frame, secret: secret).count }
    let dec = measure { _ in sink &+= LegacyV1.decode(sample, secret: secret)?.count ?? 0 }
    return Row(name: "v1 SHA-256 tag（加密前）", encodeNs: enc, decodeNs: dec, bytes: sample.count)
}

@MainActor func benchV2() -> Row {
    let key = PacketKey(secret: secret)
    let sample = try! AudioPacket(type: .audioFrame, sessionID: 1, sequence: 1, samples: frame).encode(using: key)
    let enc = measure {
        sink &+= (try? AudioPacket(type: .audioFrame, sessionID: 1, sequence: UInt64($0), samples: frame).encode(using: key))?.count ?? 0
    }
    let dec = measure { _ in sink &+= (try? AudioPacket.decode(sample, using: key))?.samples.count ?? 0 }
    return Row(name: "v2 ChaCha20-Poly1305（加密後）", encodeNs: enc, decodeNs: dec, bytes: sample.count)
}

let hkdfNs = measure(iterations: 2_000) { _ in _ = PacketKey(secret: secret) } // CryptoKit call is opaque, not elided

let mode = CommandLine.arguments.dropFirst().first ?? "both"
let rssBefore = residentMB()
let cpuBefore = cpuSeconds()
var rows: [Row] = []
if mode != "v2" { rows.append(benchV1()) }
if mode != "v1" { rows.append(benchV2()) }
let cpuUsed = cpuSeconds() - cpuBefore

print("MicHop codec benchmark · \(AudioPacket.frameSamples) samples/packet · \(ProcessInfo.processInfo.processorCount) cores · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
print("")
print("| 編解碼 | 封包大小 | 編碼 µs/包 | 解碼 µs/包 | 即時串流 CPU（單核 %） |")
print("|---|---|---|---|---|")
for r in rows {
    let cpuPercent = (r.encodeNs + r.decodeNs) * 100 / 1e9 * 100 // 100 pkt/s each way, as % of one core
    print(String(format: "| %@ | %d B | %.2f | %.2f | %.4f %% |", r.name, r.bytes, r.encodeNs / 1000, r.decodeNs / 1000, cpuPercent))
}
print("")
print(String(format: "HKDF 推導金鑰：%.2f µs（只在設定變更時跑一次）", hkdfNs / 1000))
print(String(format: "RSS：開始 %.1f MB → 結束 %.1f MB（模式 %@，量測耗 CPU %.2f s）", rssBefore, residentMB(), mode, cpuUsed))
if sink == 42 { print("") }
