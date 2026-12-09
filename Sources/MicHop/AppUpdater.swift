import AppKit
import CryptoKit
import Foundation
import MicHopCore

enum UpdateError: LocalizedError {
    case invalidResponse
    case checksumMismatch
    case extractionFailed
    case missingAppBundle

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "無法讀取 GitHub Release 資訊"
        case .checksumMismatch:
            return "下載檔案 SHA-256 驗證失敗或缺少 .sha256，已取消安裝"
        case .extractionFailed:
            return "解壓縮更新檔失敗"
        case .missingAppBundle:
            return "更新檔內找不到 MicHop.app"
        }
    }
}

enum AppUpdater {
    static let latestReleaseEndpoint = URL(string: "https://api.github.com/repos/lp250isme/michop/releases/latest")!

    static func currentVersion() -> String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.3.0"
    }

    static func checkForUpdates() async throws -> UpdateCandidate? {
        var req = URLRequest(url: latestReleaseEndpoint)
        req.timeoutInterval = 10
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MicHop/\(currentVersion())", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw UpdateError.invalidResponse
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        return UpdateEvaluator.evaluate(currentVersion: currentVersion(), release: release)
    }

    static func downloadAndInstall(_ candidate: UpdateCandidate) async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("michop-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let zipPath = tempRoot.appendingPathComponent("MicHop.zip")
        let (zipData, zipResp) = try await URLSession.shared.data(from: candidate.zipURL)
        guard let http = zipResp as? HTTPURLResponse, (200...299).contains(http.statusCode), !zipData.isEmpty else {
            throw UpdateError.invalidResponse
        }

        // Fail closed: no readable .sha256 asset means no install.
        guard let shaURL = candidate.sha256URL else {
            try? FileManager.default.removeItem(at: tempRoot)
            throw UpdateError.checksumMismatch
        }
        let (shaData, shaResp) = try await URLSession.shared.data(from: shaURL)
        guard let shaHTTP = shaResp as? HTTPURLResponse,
              (200...299).contains(shaHTTP.statusCode),
              let shaText = String(data: shaData, encoding: .utf8),
              let expectedHex = UpdateEvaluator.parseSHA256(shaText),
              SHA256.hash(data: zipData).map({ String(format: "%02x", $0) }).joined() == expectedHex
        else {
            try? FileManager.default.removeItem(at: tempRoot)
            throw UpdateError.checksumMismatch
        }

        try zipData.write(to: zipPath, options: .atomic)

        let extractDir = tempRoot.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zipPath.path, extractDir.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: tempRoot)
            throw UpdateError.extractionFailed
        }

        let newApp = extractDir.appendingPathComponent("MicHop.app")
        let newBin = newApp.appendingPathComponent("Contents/MacOS/MicHop")
        guard FileManager.default.fileExists(atPath: newBin.path) else {
            try? FileManager.default.removeItem(at: tempRoot)
            throw UpdateError.missingAppBundle
        }

        let targetAppPath: String
        if Bundle.main.bundleURL.pathExtension == "app" {
            targetAppPath = Bundle.main.bundleURL.path
        } else {
            targetAppPath = "/Applications/MicHop.app"
        }

        // Detached helper waits for current process to exit, swaps bundle, strips quarantine, and relaunches.
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        #!/bin/sh
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf "\(targetAppPath)"
        cp -R "\(newApp.path)" "\(targetAppPath)"
        xattr -dr com.apple.quarantine "\(targetAppPath)" 2>/dev/null || true
        open "\(targetAppPath)"
        rm -rf "\(tempRoot.path)"
        """
        let scriptURL = tempRoot.appendingPathComponent("apply_update.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = [scriptURL.path]
        try launcher.run()

        await MainActor.run {
            NSApplication.shared.terminate(nil)
        }
    }
}
