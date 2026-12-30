import AppKit
import Foundation
import MRunCore

@MainActor
final class UpdateController: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case downloading(ReleaseManifest)
        case installing(ReleaseManifest)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheckedAt: Date?

    let currentVersion: String
    var prepareForRelaunch: (@MainActor () -> Void)?

    private let manifestURL: URL
    private let session: URLSession
    private var automaticCheckTask: Task<Void, Never>?

    private static let automaticCheckInterval: Duration = .seconds(6 * 60 * 60)

    init(
        currentVersion: String = AppMetadata.currentVersion,
        manifestURL: URL = AppMetadata.versionManifestURL,
        session: URLSession = .shared
    ) {
        self.currentVersion = currentVersion
        self.manifestURL = manifestURL
        self.session = session
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing:
            return true
        case .idle, .upToDate, .failed:
            return false
        }
    }

    func startAutomaticChecks() {
        guard automaticCheckTask == nil else { return }
        automaticCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            while !Task.isCancelled {
                guard let self else { return }
                await self.checkForUpdates(userInitiated: false)
                try? await Task.sleep(for: Self.automaticCheckInterval)
            }
        }
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard !isBusy else { return }

        state = .checking
        do {
            let manifest = try await fetchManifest()
            lastCheckedAt = Date()

            if manifest.isNewer(than: currentVersion) {
                await downloadAndInstall(manifest, userInitiated: userInitiated)
            } else {
                state = .upToDate
                if userInitiated {
                    presentUpToDateAlert()
                }
            }
        } catch {
            let message = errorMessage(error)
            state = .failed(message)
            if userInitiated {
                presentFailureAlert(title: "暂时无法检查更新", message: message)
            }
        }
    }

    private func downloadAndInstall(_ manifest: ReleaseManifest, userInitiated: Bool) async {
        state = .downloading(manifest)
        do {
            let prepared = try await prepareUpdate(manifest: manifest)
            state = .installing(manifest)
            prepareForRelaunch?()
            try launchSwap(prepared)
            NSApp.terminate(nil)
        } catch {
            let message = errorMessage(error)
            state = .failed(message)
            if userInitiated {
                presentFailureAlert(
                    title: "自动更新失败",
                    message: "\(message)\n\n可以前往 GitHub Releases 手动下载安装。"
                )
            }
        }
    }

    private func prepareUpdate(manifest: ReleaseManifest) async throws -> PreparedUpdate {
        guard let downloadURL = manifest.download else {
            throw UpdateCheckError.missingDownloadURL
        }
        guard let checksum = manifest.sha256?.trimmingCharacters(in: .whitespacesAndNewlines),
              checksum.count == 64,
              checksum.allSatisfy(\.isHexDigit) else {
            throw UpdateCheckError.missingChecksum
        }

        let (tempURL, response) = try await session.download(from: downloadURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdateCheckError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw UpdateCheckError.downloadStatus(httpResponse.statusCode)
        }

        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            throw UpdateCheckError.notAppBundle
        }
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "dev.mrun.desktop"

        return try await Task.detached(priority: .userInitiated) {
            try UpdateInstaller.prepare(
                zipURL: tempURL,
                expectedSHA256: checksum,
                manifestVersion: manifest.normalizedVersion,
                appURL: appURL,
                expectedBundleIdentifier: bundleIdentifier
            )
        }.value
    }

    private func launchSwap(_ prepared: PreparedUpdate) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [
            prepared.scriptURL.path,
            prepared.appURL.path,
            prepared.stagedAppURL.path,
            String(ProcessInfo.processInfo.processIdentifier),
            prepared.backupAppURL.path,
            prepared.stagingRootURL.path,
        ]
        try process.run()
    }

    private func fetchManifest() async throws -> ReleaseManifest {
        var request = URLRequest(
            url: manifestURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 10
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("mrun/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdateCheckError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw UpdateCheckError.httpStatus(httpResponse.statusCode)
        }
        do {
            return try JSONDecoder().decode(ReleaseManifest.self, from: data)
        } catch {
            throw UpdateCheckError.invalidManifest
        }
    }

    private func errorMessage(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func presentUpToDateAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "已是最新版本"
        alert.informativeText = "当前版本：v\(currentVersion)"
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func presentFailureAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}

private enum UpdateCheckError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case downloadStatus(Int)
    case invalidManifest
    case missingDownloadURL
    case missingChecksum
    case notAppBundle

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "GitHub 返回了无效响应。"
        case .httpStatus(let statusCode):
            if statusCode == 404 {
                return "GitHub 上还没有发布版本信息（version.json）。"
            }
            return "GitHub 返回错误（HTTP \(statusCode)）。"
        case .downloadStatus(let statusCode):
            return "下载更新失败（HTTP \(statusCode)）。"
        case .invalidManifest:
            return "version.json 格式不正确。"
        case .missingDownloadURL:
            return "版本信息缺少下载地址。"
        case .missingChecksum:
            return "版本信息缺少 SHA-256 校验值。"
        case .notAppBundle:
            return "当前不是从 mrun.app 运行，无法自动更新。"
        }
    }
}
