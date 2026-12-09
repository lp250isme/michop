import Foundation

public struct BridgeConfig: Codable, Equatable, Sendable {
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
        self.gainDB = min(24.0, max(0.0, gainDB))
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
        self.gainDB = min(24.0, max(0.0, rawGain))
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
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("mic-bridge", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public static func load(from url: URL = defaultURL) -> BridgeConfig {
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

    public static func save(_ config: BridgeConfig, to url: URL = defaultURL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: url, options: .atomic)
    }
}
