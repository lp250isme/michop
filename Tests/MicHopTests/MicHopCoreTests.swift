import Foundation
import MicHopCore
import Testing

@Suite("AudioPacket v2 加密編解碼")
struct AudioPacketTests {
    let key = PacketKey(secret: "my-secret-token")

    @Test("v2 音訊封包加密後解密完全一致，且密文不含明文 PCM")
    func roundTripAudioFrame() throws {
        let samples: [Int16] = [-32768, -1000, 0, 1000, 32767]
        let packet = AudioPacket(type: .audioFrame, sessionID: 0xDEADBEEF, sequence: 42, samples: samples)
        let data = try packet.encode(using: key)

        #expect(data.count == AudioPacket.headerSize + samples.count * 2 + AudioPacket.tagSize)
        #expect(data[4] == 2)
        let plainPCM = Data(samples.flatMap { s in withUnsafeBytes(of: s.littleEndian, Array.init) })
        #expect(data.range(of: plainPCM) == nil)
        #expect(try AudioPacket.decode(data, using: key) == packet)
    }

    @Test("心跳封包不含音訊樣本也能正確往返；Data 切片（非 0 起點）也能解")
    func roundTripHeartbeat() throws {
        let hb = AudioPacket(type: .heartbeat, sessionID: 1, sequence: UInt64.max - 1)
        let data = try hb.encode(using: key)
        #expect(data.count == AudioPacket.headerSize + AudioPacket.tagSize)
        #expect(try AudioPacket.decode(data, using: key) == hb)
        let sliced = (Data([0xFF]) + data).dropFirst()
        #expect(try AudioPacket.decode(sliced, using: key) == hb)
    }

    @Test("同一把金鑰下不同 session／序號產生不同密文（nonce 不重複）")
    func distinctNonces() throws {
        let a = try AudioPacket(type: .audioFrame, sessionID: 1, sequence: 1, samples: [5, 5]).encode(using: key)
        let b = try AudioPacket(type: .audioFrame, sessionID: 1, sequence: 2, samples: [5, 5]).encode(using: key)
        let c = try AudioPacket(type: .audioFrame, sessionID: 2, sequence: 1, samples: [5, 5]).encode(using: key)
        #expect(a[18...] != b[18...])
        #expect(a[18...] != c[18...])
    }

    @Test("錯誤金鑰、竄改密文、竄改標頭（AAD）、截斷都會被拒")
    func rejectsInvalidPackets() throws {
        let data = try AudioPacket(type: .audioFrame, sessionID: 7, sequence: 99, samples: [10, 20, 30])
            .encode(using: key)

        #expect(throws: PacketError.authenticationFailed) {
            try AudioPacket.decode(data, using: PacketKey(secret: "wrong-secret"))
        }
        for index in [5, 6, 12, 17, 18, data.count - 1] { // type, sessionID, sequence, ciphertext, tag
            var tampered = [UInt8](data)
            tampered[index] ^= index == 5 ? 0x03 : 0x01 // type 1 → 2 stays a valid PacketType
            #expect(throws: PacketError.authenticationFailed) {
                try AudioPacket.decode(Data(tampered), using: key)
            }
        }
        #expect(throws: PacketError.authenticationFailed) { try AudioPacket.decode(data.dropLast(1), using: key) }
        #expect(throws: PacketError.malformed) { try AudioPacket.decode(data.prefix(20), using: key) }
        #expect(throws: PacketError.malformed) { try AudioPacket.decode(Data([0x00, 0x01]), using: key) }
        #expect(throws: PacketError.malformed) { try AudioPacket.decode(Data("HTTP/1.1 200".utf8), using: key) }
    }

    @Test("收到 MicBridge v1 封包回傳 peerTooOld 與明確提示，新版回傳 peerTooNew")
    func versionMismatch() throws {
        // v1 layout: "MICB" | 1 | type | count(2) | seq(4) | sha-tag(4) | PCM
        let v1: [UInt8] = [0x4D, 0x49, 0x43, 0x42, 1, 1, 0, 1, 0, 0, 0, 9, 0xAA, 0xBB, 0xCC, 0xDD, 0x10, 0x00]
        #expect(throws: PacketError.peerTooOld(version: 1)) { try AudioPacket.decode(Data(v1), using: key) }
        #expect(PacketError.peerTooOld(version: 1).userMessage == "對端版本過舊，請更新至 MicHop")

        var v3 = [UInt8](try AudioPacket(type: .heartbeat, sessionID: 1, sequence: 1).encode(using: key))
        v3[4] = 3
        #expect(throws: PacketError.peerTooNew(version: 3)) { try AudioPacket.decode(Data(v3), using: key) }
        #expect(PacketError.authenticationFailed.userMessage == nil)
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

    @Test("增益上限 40 dB：小訊號放大約 100 倍、超過上限被夾住、滿幅不超過 ±1")
    func gainCeilingIs40dB() throws {
        #expect(BridgeConfig.maxGainDB == 40.0)
        let tiny: [Float] = [0.005, -0.005]
        let boosted = AudioPacket.applyGain(tiny, gainDB: 40.0)
        #expect(abs(boosted[0] - 0.5) < 0.001)
        #expect(abs(boosted[1] + 0.5) < 0.001)
        #expect(AudioPacket.applyGain(tiny, gainDB: 60.0) == boosted)

        let full = AudioPacket.applyGain([1.0, -1.0], gainDB: 40.0)
        #expect(full[0] > 0.97 && full[0] < 0.981)
        #expect(full[1] < -0.97 && full[1] > -0.981)

        #expect(BridgeConfig(gainDB: 55).gainDB == 40.0)
        let json = #"{"gainDB":33.5}"#
        #expect(try JSONDecoder().decode(BridgeConfig.self, from: Data(json.utf8)).gainDB == 33.5)
        let tooHigh = #"{"gainDB":99}"#
        #expect(try JSONDecoder().decode(BridgeConfig.self, from: Data(tooHigh.utf8)).gainDB == 40.0)
    }

    @Test("舊版 config.json 缺少 gainDB 欄位時能向下相容解碼為 0 dB")
    func configBackwardCompatibility() throws {
        let legacyJSON = #"{"peerHost":"100.64.0.2","port":48200,"sharedSecret":"abc","micNameKeyword":"BOYA","virtualDeviceKeyword":"BlackHole 2ch","feedLocalVirtualDevice":true,"enabled":true}"#
        let decoded = try JSONDecoder().decode(BridgeConfig.self, from: Data(legacyJSON.utf8))
        #expect(decoded.gainDB == 0.0)
        #expect(decoded.peerHost == "100.64.0.2")
    }
}

@Suite("ReplayWindow 防重放")
struct ReplayWindowTests {
    @Test("遞增序號全收；重複序號拒收")
    func rejectsDuplicates() {
        var w = ReplayWindow()
        var ok: Bool
        ok = w.accept(sessionID: 1, sequence: 10, now: 0); #expect(ok)
        ok = w.accept(sessionID: 1, sequence: 11, now: 0); #expect(ok)
        ok = w.accept(sessionID: 1, sequence: 11, now: 0); #expect(!ok)
        ok = w.accept(sessionID: 1, sequence: 10, now: 0); #expect(!ok)
    }

    @Test("視窗內亂序可收一次；落後超過 64 拒收；大跳號後舊位元清空")
    func toleratesReorderingWithinWindow() {
        var w = ReplayWindow()
        var ok: Bool
        ok = w.accept(sessionID: 1, sequence: 100, now: 0); #expect(ok)
        ok = w.accept(sessionID: 1, sequence: 98, now: 0); #expect(ok)
        ok = w.accept(sessionID: 1, sequence: 98, now: 0); #expect(!ok)
        ok = w.accept(sessionID: 1, sequence: 37, now: 0); #expect(ok)   // offset 63: still inside
        ok = w.accept(sessionID: 1, sequence: 36, now: 0); #expect(!ok)  // offset 64: too old
        ok = w.accept(sessionID: 1, sequence: 1_000, now: 0); #expect(ok)
        ok = w.accept(sessionID: 1, sequence: 999, now: 0); #expect(ok)
        ok = w.accept(sessionID: 1, sequence: 100, now: 0); #expect(!ok)
    }

    @Test("對端換新 sessionID：新 session 從頭開始，舊 session 閒置後退役、永久拒收")
    func newSessionResetsAndRetiresOld() {
        var w = ReplayWindow()
        var ok: Bool
        ok = w.accept(sessionID: 1, sequence: 500, now: 0); #expect(ok)
        ok = w.accept(sessionID: 2, sequence: 1, now: 10); #expect(ok)  // peer relaunched, seq restarts
        ok = w.accept(sessionID: 2, sequence: 2, now: 10); #expect(ok)
        ok = w.accept(sessionID: 1, sequence: 501, now: 10); #expect(!ok) // old session retired
        ok = w.accept(sessionID: 1, sequence: 9_999, now: 20); #expect(!ok)
    }

    @Test("重放舊錄音無法把正在講話的對端踢掉")
    func replayCannotEvictLivePeer() {
        var w = ReplayWindow()
        var ok: Bool
        for id: UInt32 in 1...4 {
            ok = w.accept(sessionID: id, sequence: 1, now: 0)
            #expect(ok)
        }
        ok = w.accept(sessionID: 99, sequence: 1, now: 1); #expect(!ok)  // all four still live
        ok = w.accept(sessionID: 4, sequence: 2, now: 4.5); #expect(ok) // session 4 keeps talking
        ok = w.accept(sessionID: 99, sequence: 1, now: 5); #expect(ok)    // 1–3 went quiet, retired
        ok = w.accept(sessionID: 4, sequence: 3, now: 5); #expect(ok)     // live peer unaffected
        ok = w.accept(sessionID: 1, sequence: 2, now: 5); #expect(!ok)
    }
}

@Suite("設定檔遷移（MicBridge → MicHop）")
struct ConfigMigrationTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("michop-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("新路徑不存在、舊路徑存在時：複製到新路徑，舊檔原封不動")
    func migratesLegacyConfig() throws {
        let root = try tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = root.appendingPathComponent("mic-bridge/config.json")
        let fresh = root.appendingPathComponent("michop/config.json")
        let old = BridgeConfig(peerHost: "peer.example", sharedSecret: "legacy-secret", gainDB: 12)
        try ConfigStore.save(old, to: legacy)
        let legacyBytes = try Data(contentsOf: legacy)

        let loaded = ConfigStore.load(from: fresh, legacyURL: legacy)

        #expect(loaded == old)
        #expect(FileManager.default.fileExists(atPath: fresh.path))
        #expect(try Data(contentsOf: legacy) == legacyBytes)
    }

    @Test("新路徑已存在時不被舊檔覆蓋")
    func doesNotOverwriteExistingConfig() throws {
        let root = try tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = root.appendingPathComponent("mic-bridge/config.json")
        let fresh = root.appendingPathComponent("michop/config.json")
        try ConfigStore.save(BridgeConfig(peerHost: "old", sharedSecret: "a"), to: legacy)
        try ConfigStore.save(BridgeConfig(peerHost: "new", sharedSecret: "b"), to: fresh)

        #expect(ConfigStore.load(from: fresh, legacyURL: legacy).peerHost == "new")
    }

    @Test("兩邊都沒有時產生新設定與金鑰，且不建立舊路徑")
    func createsFreshConfigWhenNothingExists() throws {
        let root = try tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = root.appendingPathComponent("mic-bridge/config.json")
        let fresh = root.appendingPathComponent("michop/config.json")

        let loaded = ConfigStore.load(from: fresh, legacyURL: legacy)

        #expect(!loaded.trimmedSecret.isEmpty)
        #expect(FileManager.default.fileExists(atPath: fresh.path))
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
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
        #expect(InputActivityFilter.isExternalRecordingProcess(bundleID: "me.kv.michop", pid: 100, selfPID: 100) == false)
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
            htmlURL: "https://github.com/lp250isme/michop/releases/tag/v0.3.0",
            assets: [
                .init(name: "MicHop-v0.3.0-macos-arm64.zip", browserDownloadURL: "https://example.com/MicHop-v0.3.0-macos-arm64.zip"),
                .init(name: "MicHop-v0.3.0-macos-arm64.zip.sha256", browserDownloadURL: "https://example.com/MicHop-v0.3.0-macos-arm64.zip.sha256"),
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
        #expect(UpdateEvaluator.parseSHA256("\(validHex)  build/MicHop.zip\n") == validHex)
        #expect(UpdateEvaluator.parseSHA256("not-a-hash  file.zip") == nil)
        #expect(UpdateEvaluator.parseSHA256("") == nil)
    }
}
