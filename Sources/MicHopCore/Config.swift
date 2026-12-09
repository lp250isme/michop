import Foundation

public struct BridgeConfig: Codable, Equatable, Sendable {
    /// Software gain ceiling in dB (40 dB ≈ 100× linear); the tanh soft limiter keeps loud peaks from clipping.
    public static let maxGainDB: Double = 40.0

    public var peerHost: String
    public var port: UInt16
    public var sharedSecret: String
    public var micNameKeyword: String
    public var virtualDeviceKeyword: String
    public var feedLocalVirtualDevice: Bool
    public var onDemandVirtualOutput: Bool
    public var enabled: Bool
    public var gainDB: Double

    public init(
        peerHost: String = "",
        port: UInt16 = 48200,
        sharedSecret: String = "",
        micNameKeyword: String = "BOYA CastMic G30",
        virtualDeviceKeyword: String = "BlackHole 2ch",
        feedLocalVirtualDevice: Bool = true,
        onDemandVirtualOutput: Bool = true,
        enabled: Bool = true,
        gainDB: Double = 0.0
    ) {
        self.peerHost = peerHost
        self.port = port
        self.sharedSecret = sharedSecret
        self.micNameKeyword = micNameKeyword
        self.virtualDeviceKeyword = virtualDeviceKeyword
        self.feedLocalVirtualDevice = feedLocalVirtualDevice
        self.onDemandVirtualOutput = onDemandVirtualOutput
        self.enabled = enabled
        self.gainDB = min(Self.maxGainDB, max(0.0, gainDB))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.peerHost = try c.decodeIfPresent(String.self, forKey: .peerHost) ?? ""
        self.port = try c.decodeIfPresent(UInt16.self, forKey: .port) ?? 48200
        self.sharedSecret = try c.decodeIfPresent(String.self, forKey: .sharedSecret) ?? ""
        self.micNameKeyword = try c.decodeIfPresent(String.self, forKey: .micNameKeyword) ?? "BOYA CastMic G30"
        self.virtualDeviceKeyword = try c.decodeIfPresent(String.self, forKey: .virtualDeviceKeyword) ?? "BlackHole 2ch"
        self.feedLocalVirtualDevice = try c.decodeIfPresent(Bool.self, forKey: .feedLocalVirtualDevice) ?? true
        self.onDemandVirtualOutput = try c.decodeIfPresent(Bool.self, forKey: .onDemandVirtualOutput) ?? true
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        let rawGain = try c.decodeIfPresent(Double.self, forKey: .gainDB) ?? 0.0
        self.gainDB = min(Self.maxGainDB, max(0.0, rawGain))
    }

    public static func generateSecret(byteCount: Int = 12) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        for i in 0..<byteCount {
            bytes[i] = UInt8.random(in: 0...255)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public var trimmedPeerHost: String {
        peerHost.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedSecret: String {
        sharedSecret.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum ConfigStore {
    public static var defaultURL: URL { configURL(folder: "michop") }

    /// Pre-rename (MicBridge) location; read once to migrate, never written or deleted.
    public static var legacyDefaultURL: URL { configURL(folder: "mic-bridge") }

    private static func configURL(folder: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public static func load(from url: URL = defaultURL, legacyURL: URL? = legacyDefaultURL) -> BridgeConfig {
        migrateLegacyIfNeeded(to: url, from: legacyURL)
        guard let data = try? Data(contentsOf: url),
              var config = try? JSONDecoder().decode(BridgeConfig.self, from: data)
        else {
            var fresh = BridgeConfig()
            fresh.sharedSecret = BridgeConfig.generateSecret()
            try? save(fresh, to: url)
            return fresh
        }
        if config.trimmedSecret.isEmpty {
            config.sharedSecret = BridgeConfig.generateSecret()
            try? save(config, to: url)
        }
        return config
    }

    /// Copies (not moves) the old config so upgrading users keep their peer IP and shared secret,
    /// and the original stays put for rollback.
    static func migrateLegacyIfNeeded(to url: URL, from legacy: URL?) {
        let fm = FileManager.default
        guard let legacy,
              !fm.fileExists(atPath: url.path),
              fm.fileExists(atPath: legacy.path)
        else { return }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: legacy, to: url)
    }

    public static func save(_ config: BridgeConfig, to url: URL = defaultURL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: url, options: .atomic)
    }
}
