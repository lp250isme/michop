import Foundation

public struct SemanticVersion: Equatable, Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
        let base = stripped.split(separator: "-", maxSplits: 1).first.map(String.init) ?? stripped
        let parts = base.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3, parts.allSatisfy({ $0 >= 0 }) else { return nil }
        self.major = parts[0]
        self.minor = parts[1]
        self.patch = parts[2]
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    public var description: String {
        "\(major).\(minor).\(patch)"
    }
}

public struct GitHubRelease: Codable, Equatable, Sendable {
    public struct Asset: Codable, Equatable, Sendable {
        public let name: String
        public let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }

        public init(name: String, browserDownloadURL: String) {
            self.name = name
            self.browserDownloadURL = browserDownloadURL
        }
    }

    public let tagName: String
    public let htmlURL: String
    public let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case assets
    }

    public init(tagName: String, htmlURL: String, assets: [Asset]) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.assets = assets
    }
}

public struct UpdateCandidate: Equatable, Sendable {
    public let version: SemanticVersion
    public let tagName: String
    public let zipURL: URL
    public let sha256URL: URL?
    public let releaseURL: URL?

    public init(version: SemanticVersion, tagName: String, zipURL: URL, sha256URL: URL?, releaseURL: URL?) {
        self.version = version
        self.tagName = tagName
        self.zipURL = zipURL
        self.sha256URL = sha256URL
        self.releaseURL = releaseURL
    }
}

public enum UpdateEvaluator {
    public static func evaluate(currentVersion: String, release: GitHubRelease) -> UpdateCandidate? {
        guard let current = SemanticVersion(parsing: currentVersion),
              let latest = SemanticVersion(parsing: release.tagName),
              latest > current
        else {
            return nil
        }

        guard let zipAsset = release.assets.first(where: {
            $0.name.hasSuffix("-macos-arm64.zip") || $0.name.hasSuffix(".zip")
        }), let zipURL = URL(string: zipAsset.browserDownloadURL) else {
            return nil
        }

        let shaAsset = release.assets.first(where: { $0.name == zipAsset.name + ".sha256" })
        let shaURL = shaAsset.flatMap { URL(string: $0.browserDownloadURL) }
        let releaseURL = URL(string: release.htmlURL)

        return UpdateCandidate(
            version: latest,
            tagName: release.tagName,
            zipURL: zipURL,
            sha256URL: shaURL,
            releaseURL: releaseURL
        )
    }

    /// Parses standard `shasum -a 256` output (`<64-hex>  filename`) and returns lowercase 64-char hex.
    public static func parseSHA256(_ content: String) -> String? {
        guard let firstToken = content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .first
        else {
            return nil
        }
        let hex = String(firstToken).lowercased()
        guard hex.count == 64, hex.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else {
            return nil
        }
        return hex
    }
}
