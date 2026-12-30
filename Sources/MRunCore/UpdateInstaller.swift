import CryptoKit
import Foundation

public struct PreparedUpdate: Sendable {
    public let appURL: URL
    public let stagedAppURL: URL
    public let backupAppURL: URL
    public let stagingRootURL: URL
    public let scriptURL: URL

    public init(
        appURL: URL,
        stagedAppURL: URL,
        backupAppURL: URL,
        stagingRootURL: URL,
        scriptURL: URL
    ) {
        self.appURL = appURL
        self.stagedAppURL = stagedAppURL
        self.backupAppURL = backupAppURL
        self.stagingRootURL = stagingRootURL
        self.scriptURL = scriptURL
    }
}

public enum UpdateInstallError: LocalizedError, Equatable {
    case checksumMismatch
    case appNotWritable(String)
    case translocated
    case invalidArchive
    case versionMismatch(expected: String, actual: String)
    case bundleIdentifierMismatch
    case signatureInvalid(String)
    case commandFailed(String, Int32, String)

    public var errorDescription: String? {
        switch self {
        case .checksumMismatch:
            return "更新包 SHA-256 校验失败。"
        case .appNotWritable(let path):
            return "没有权限替换 \(path) 中的 mrun.app，请手动下载更新。"
        case .translocated:
            return "当前运行位置不支持自动更新，请把 mrun.app 移到「应用程序」后再试。"
        case .invalidArchive:
            return "更新包内容不完整。"
        case .versionMismatch(let expected, let actual):
            return "更新包版本不匹配（期望 \(expected)，实际 \(actual)）。"
        case .bundleIdentifierMismatch:
            return "更新包不是 mrun 应用。"
        case .signatureInvalid(let output):
            return output.isEmpty ? "更新包签名校验失败。" : "更新包签名校验失败：\(output)"
        case .commandFailed(let command, let status, let output):
            let detail = output.isEmpty ? "" : "：\(output)"
            return "\(command) 执行失败（退出码 \(status)）\(detail)"
        }
    }
}

public enum UpdateInstaller {
    public static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if data.isEmpty {
                break
            }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", Int($0)) }.joined()
    }

    public static func prepare(
        zipURL: URL,
        expectedSHA256: String,
        manifestVersion: String,
        appURL: URL,
        expectedBundleIdentifier: String
    ) throws -> PreparedUpdate {
        let actual = try sha256Hex(of: zipURL)
        guard actual == expectedSHA256.lowercased() else {
            throw UpdateInstallError.checksumMismatch
        }
        guard !appURL.path.contains("/AppTranslocation/") else {
            throw UpdateInstallError.translocated
        }
        let parent = appURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw UpdateInstallError.appNotWritable(parent.path)
        }

        let stagingRoot = parent.appendingPathComponent(
            ".mrun-update-\(UUID().uuidString)",
            isDirectory: true
        )
        let extractDir = stagingRoot.appendingPathComponent("extract", isDirectory: true)
        let stagedApp = stagingRoot.appendingPathComponent("mrun.app", isDirectory: true)
        let backupApp = stagingRoot.appendingPathComponent("mrun-backup.app", isDirectory: true)
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-apply-update-\(UUID().uuidString).sh")

        do {
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            try run("/usr/bin/ditto", ["-x", "-k", zipURL.path, extractDir.path])

            let extractedApp = extractDir.appendingPathComponent("mrun.app", isDirectory: true)
            let executable = extractedApp.appendingPathComponent("Contents/MacOS/MRun")
            let infoURL = extractedApp.appendingPathComponent("Contents/Info.plist")
            guard FileManager.default.isExecutableFile(atPath: executable.path),
                  FileManager.default.fileExists(atPath: infoURL.path) else {
                throw UpdateInstallError.invalidArchive
            }

            let info = try infoDictionary(at: infoURL)
            let actualVersion = (info["CFBundleShortVersionString"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard actualVersion == manifestVersion else {
                throw UpdateInstallError.versionMismatch(
                    expected: manifestVersion,
                    actual: actualVersion
                )
            }
            let actualBundleID = info["CFBundleIdentifier"] as? String ?? ""
            guard actualBundleID == expectedBundleIdentifier else {
                throw UpdateInstallError.bundleIdentifierMismatch
            }

            do {
                try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", extractedApp.path])
            } catch let error as UpdateInstallError {
                if case .commandFailed(_, _, let output) = error {
                    throw UpdateInstallError.signatureInvalid(output)
                }
                throw error
            }

            try FileManager.default.moveItem(at: extractedApp, to: stagedApp)
            try swapScript.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: scriptURL.path
            )

            return PreparedUpdate(
                appURL: appURL,
                stagedAppURL: stagedApp,
                backupAppURL: backupApp,
                stagingRootURL: stagingRoot,
                scriptURL: scriptURL
            )
        } catch {
            try? FileManager.default.removeItem(at: stagingRoot)
            try? FileManager.default.removeItem(at: scriptURL)
            throw error
        }
    }

    private static func infoDictionary(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any] else {
            throw UpdateInstallError.invalidArchive
        }
        return plist
    }

    private static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            throw UpdateInstallError.commandFailed(executable, -1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw UpdateInstallError.commandFailed(executable, process.terminationStatus, output)
        }
    }

    private static let swapScript = """
    #!/bin/zsh
    set -u

    APP="$1"
    NEW="$2"
    PID="$3"
    BACKUP="$4"
    STAGING="$5"

    while /bin/kill -0 "$PID" 2>/dev/null; do
        /bin/sleep 0.2
    done

    if ! /bin/mv "$APP" "$BACKUP"; then
        /bin/rm -rf "$STAGING" 2>/dev/null || true
        exit 1
    fi

    if /bin/mv "$NEW" "$APP"; then
        /usr/bin/xattr -dr com.apple.quarantine "$APP" >/dev/null 2>&1 || true
        if /usr/bin/open -n "$APP"; then
            /bin/rm -rf "$BACKUP" "$STAGING" 2>/dev/null || true
            exit 0
        fi
    fi

    /bin/rm -rf "$APP" 2>/dev/null || true
    /bin/mv "$BACKUP" "$APP" 2>/dev/null || true
    /bin/rm -rf "$STAGING" 2>/dev/null || true
    /usr/bin/open "$APP" >/dev/null 2>&1 || true
    exit 1
    """
}
