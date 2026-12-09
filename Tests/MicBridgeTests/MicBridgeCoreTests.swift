import Foundation
import MicBridgeCore
import Testing

@Suite("AudioPacket 編解碼與驗證")
struct AudioPacketTests {
    @Test("音訊封包編碼再解碼完全一致")
    func roundTripAudioFrame() {
        let samples: [Int16] = [-32768, -1000, 0, 1000, 32767]
        let packet = AudioPacket(type: .audioFrame, sequence: 42, samples: samples)
        let data = packet.encode(secret: "my-secret-token")

        #expect(data.count == AudioPacket.headerSize + samples.count * 2)
        let decoded = AudioPacket.decode(data, secret: "my-secret-token")
        #expect(decoded == packet)
    }

    @Test("心跳封包不含音訊樣本也能正確往返")
    func roundTripHeartbeat() {
        let hb = AudioPacket(type: .heartbeat, sequence: 7)
        let data = hb.encode(secret: "s3cr3t")
        #expect(data.count == AudioPacket.headerSize)
        #expect(AudioPacket.decode(data, secret: "s3cr3t") == hb)
    }

    @Test("金鑰不符、封包截斷或竄改標頭都會被拒")
    func rejectsInvalidPackets() {
        let packet = AudioPacket(type: .audioFrame, sequence: 99, samples: [10, 20, 30])
        let data = packet.encode(secret: "correct-secret")

        #expect(AudioPacket.decode(data, secret: "wrong-secret") == nil)
        #expect(AudioPacket.decode(data.dropLast(1), secret: "correct-secret") == nil)
        #expect(AudioPacket.decode(Data([0x00, 0x01]), secret: "correct-secret") == nil)

        var tampered = [UInt8](data)
        tampered[11] ^= 0xFF // 改動 sequence
        #expect(AudioPacket.decode(Data(tampered), secret: "correct-secret") == nil)
    }

    @Test("RMS 電平計算：全靜音為 -60 dB，滿幅為 0 dB")
    func rmsDBBounds() {
        #expect(AudioPacket.rmsDB(of: []) == -60.0)
        #expect(AudioPacket.rmsDB(of: [0, 0, 0, 0]) == -60.0)
        #expect(AudioPacket.rmsDB(of: [1.0, -1.0, 1.0, -1.0]) == 0.0)
        let mid = AudioPacket.rmsDB(of: [0.1, -0.1, 0.1, -0.1])
        #expect(mid > -21.0 && mid < -19.0)
    }

    @Test("軟體增益：0 dB 原樣通過、+6 dB 約兩倍、高增益軟限幅不破音")
    func gainAndSoftLimiter() {
        let quiet: [Float] = [0.05, -0.05, 0.1]
        #expect(AudioPacket.applyGain(quiet, gainDB: 0) == quiet)

        let boosted = AudioPacket.applyGain(quiet, gainDB: 6.0206)
        #expect(abs(boosted[0] - 0.10) < 0.002)
        #expect(abs(boosted[1] + 0.10) < 0.002)

        let loud: [Float] = [0.5, -0.5]
        let maxBoost = AudioPacket.applyGain(loud, gainDB: 24.0)
        #expect(maxBoost[0] > 0.75 && maxBoost[0] < 0.99)
        #expect(maxBoost[1] < -0.75 && maxBoost[1] > -0.99)
    }

    @Test("舊版 config.json 缺少 gainDB 欄位時能向下相容解碼為 0 dB")
    func configBackwardCompatibility() throws {
        let legacyJSON = #"{"peerHost":"100.64.0.2","port":48200,"sharedSecret":"abc","micNameKeyword":"BOYA","virtualDeviceKeyword":"BlackHole 2ch","feedLocalVirtualDevice":true,"enabled":true}"#
        let decoded = try JSONDecoder().decode(BridgeConfig.self, from: Data(legacyJSON.utf8))
        #expect(decoded.gainDB == 0.0)
        #expect(decoded.peerHost == "100.64.0.2")
    }
}

@Suite("AudioRingBuffer 抖動緩衝")
struct AudioRingBufferTests {
    @Test("未達預先緩衝門檻前輸出靜音，達標後依序輸出")
    func prebufferAndRead() {
        let rb = AudioRingBuffer(capacity: 16, prebufferSamples: 4)
        rb.write([0.1, 0.2])
        #expect(rb.readArray(count: 2) == [0, 0]) // 尚未 primed

        rb.write([0.3, 0.4])
        #expect(rb.availableSamples == 4)
        #expect(rb.readArray(count: 4) == [0.1, 0.2, 0.3, 0.4])
    }

    @Test("Underrun 時補齊靜音並記錄次數，不回傳垃圾值")
    func underrunPadsSilence() {
        let rb = AudioRingBuffer(capacity: 16, prebufferSamples: 2)
        rb.write([0.5, 0.6, 0.7])
        let out = rb.readArray(count: 5)
        #expect(out == [0.5, 0.6, 0.7, 0, 0])
        #expect(rb.stats.underruns == 1)
    }

    @Test("Overrun 時丟棄最舊樣本以維持低延遲")
    func overrunDropsOldest() {
        let rb = AudioRingBuffer(capacity: 4, prebufferSamples: 2)
        rb.write([1, 2, 3, 4, 5, 6])
        #expect(rb.stats.overruns == 2)
        #expect(rb.readArray(count: 4) == [3, 4, 5, 6])
    }
}

@Suite("裝置比對與角色判定")
struct AudioDeviceMatcherTests {
    let devices: [AudioDeviceInfo] = [
        AudioDeviceInfo(id: 10, uid: "boya-out", name: "BOYA CastMic G30", inputChannels: 0, outputChannels: 2, sampleRate: 48_000),
        AudioDeviceInfo(id: 11, uid: "boya-in", name: "BOYA CastMic G30", inputChannels: 1, outputChannels: 0, sampleRate: 48_000),
        AudioDeviceInfo(id: 20, uid: "bh-2ch", name: "BlackHole 2ch", inputChannels: 2, outputChannels: 2, sampleRate: 48_000),
        AudioDeviceInfo(id: 30, uid: "builtin", name: "MacBook Pro Microphone", inputChannels: 1, outputChannels: 0, sampleRate: 48_000),
    ]

    @Test("同名雙裝置時只選有輸入聲道的 BOYA 麥克風，跳過監聽輸出")
    func picksInputDeviceOverOutputSubdevice() {
        let mic = AudioDeviceMatcher.findSourceMic(in: devices, keyword: "boya")
        #expect(mic?.id == 11)
        #expect(mic?.inputChannels == 1)
    }

    @Test("空關鍵字不誤配任何裝置")
    func emptyKeywordMatchesNothing() {
        #expect(AudioDeviceMatcher.findSourceMic(in: devices, keyword: "   ") == nil)
        #expect(AudioDeviceMatcher.findVirtualOutput(in: devices, keyword: "") == nil)
    }

    @Test("角色自動切換邏輯：暫停 / 發送端 / 接收端 / 待機 / 缺虛擬裝置")
    func roleResolution() {
        let mic = devices[1]
        let bh = devices[2]

        #expect(AudioDeviceMatcher.resolveRole(enabled: false, sourceMic: mic, virtualOutput: bh, receivingFromPeer: false) == .paused)
        #expect(AudioDeviceMatcher.resolveRole(enabled: true, sourceMic: mic, virtualOutput: bh, receivingFromPeer: false) == .sender)
        #expect(AudioDeviceMatcher.resolveRole(enabled: true, sourceMic: nil, virtualOutput: bh, receivingFromPeer: true) == .receiver)
        #expect(AudioDeviceMatcher.resolveRole(enabled: true, sourceMic: nil, virtualOutput: bh, receivingFromPeer: false) == .standby)
        #expect(AudioDeviceMatcher.resolveRole(enabled: true, sourceMic: nil, virtualOutput: nil, receivingFromPeer: true) == .missingVirtualDevice)
    }

    @Test("按需輸出過濾：排除系統／遠端／音訊路由常駐程式，放行真正錄音 App 與空 bundleID helper")
    func inputActivityFilter() {
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "me.kv.mic-bridge", pid: 100, selfPID: 100) == false)
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "app.yosei.mac", pid: 200, selfPID: 100) == false)
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "com.finetuneapp.FineTune", pid: 201, selfPID: 100) == false)
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "com.apple.Sound-Settings.extension", pid: 202, selfPID: 100) == false)
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "com.apple.replayd", pid: 203, selfPID: 100) == false)

        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "com.typeless.Typeless", pid: 300, selfPID: 100) == true)
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "", pid: 301, selfPID: 100) == true)
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "us.zoom.xos", pid: 302, selfPID: 100) == true)
    }
}

@Suite("版本比對與自動更新驗證")
struct UpdateCheckerTests {
    @Test("SemanticVersion 解析與大小比較正確")
    func versionParsingAndComparison() {
        #expect(SemanticVersion(parsing: "v0.2.0")! < SemanticVersion(parsing: "v0.3.0")!)
        #expect(SemanticVersion(parsing: "0.2.0")! < SemanticVersion(parsing: "0.10.0")!)
        #expect(SemanticVersion(parsing: "v1.0.0-beta.1") == SemanticVersion(parsing: "1.0.0"))
        #expect(SemanticVersion(parsing: "invalid") == nil)
    }

    @Test("新版 Release 回傳 UpdateCandidate，同版或無 zip 檔則回 nil")
    func evaluatesReleaseCandidate() {
        let release = GitHubRelease(
            tagName: "v0.3.0",
            htmlURL: "https://github.com/lp250isme/mic-bridge/releases/tag/v0.3.0",
            assets: [
                .init(name: "MicBridge-v0.3.0-macos-arm64.zip", browserDownloadURL: "https://example.com/MicBridge-v0.3.0-macos-arm64.zip"),
                .init(name: "MicBridge-v0.3.0-macos-arm64.zip.sha256", browserDownloadURL: "https://example.com/MicBridge-v0.3.0-macos-arm64.zip.sha256"),
            ]
        )

        let candidate = UpdateEvaluator.evaluate(currentVersion: "0.2.0", release: release)
        #expect(candidate?.version == SemanticVersion(parsing: "0.3.0"))
        #expect(candidate?.sha256URL != nil)

        #expect(UpdateEvaluator.evaluate(currentVersion: "0.3.0", release: release) == nil)
        #expect(UpdateEvaluator.evaluate(currentVersion: "0.4.0", release: release) == nil)

        let emptyRelease = GitHubRelease(tagName: "v0.3.0", htmlURL: "https://example.com", assets: [])
        #expect(UpdateEvaluator.evaluate(currentVersion: "0.2.0", release: emptyRelease) == nil)
    }

    @Test("SHA-256 校驗字串解析正確並拒收非 64 位十六進位")
    func parsesSHA256() {
        let validHex = String(repeating: "a1", count: 32)
        #expect(UpdateEvaluator.parseSHA256("\(validHex)  build/MicBridge.zip\n") == validHex)
        #expect(UpdateEvaluator.parseSHA256("not-a-hash  file.zip") == nil)
        #expect(UpdateEvaluator.parseSHA256("") == nil)
    }
}
