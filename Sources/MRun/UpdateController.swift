import AppKit
import Foundation
import MRunCore

@MainActor
final class UpdateController: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(ReleaseManifest)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheckedAt: Date?

    let currentVersion: String

    private let manifestURL: URL
    private let session: URLSession
    private var automaticCheckTask: Task<Void, Never>?
    private var promptedVersions: Set<String> = []

    private static let dismissedVersionKey = "mrun.dismissedUpdateVersion"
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

    var availableUpdate: ReleaseManifest? {
        if case .available(let manifest) = state {
            return manifest
        }
        return nil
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
        if case .checking = state {
            return
        }

        state = .checking
        do {
            let manifest = try await fetchManifest()
            lastCheckedAt = Date()

            if manifest.isNewer(than: currentVersion) {
                state = .available(manifest)
                if userInitiated || shouldPromptAutomatically(for: manifest) {
                    presentUpdateAlert(for: manifest)
                }
            } else {
                state = .upToDate
                if userInitiated {
                    presentUpToDateAlert()
                }
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            state = .failed(message)
            if userInitiated {
                presentFailureAlert(message: message)
            }
        }
    }

    func openDownload(for manifest: ReleaseManifest) {
        let target = manifest.download ?? manifest.releasePage ?? AppMetadata.releasesURL
        NSWorkspace.shared.open(target)
    }

    func openReleasePage(for manifest: ReleaseManifest) {
        NSWorkspace.shared.open(manifest.releasePage ?? AppMetadata.releasesURL)
    }

    private func shouldPromptAutomatically(for manifest: ReleaseManifest) -> Bool {
        let version = manifest.normalizedVersion
        if promptedVersions.contains(version) {
            return false
        }
        if UserDefaults.standard.string(forKey: Self.dismissedVersionKey) == version {
            return false
        }
        promptedVersions.insert(version)
        return true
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

    private func presentUpdateAlert(for manifest: ReleaseManifest) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "发现新版本 v\(manifest.normalizedVersion)"

        var lines = ["当前版本：v\(currentVersion)"]
        if let notes = manifest.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            lines.append(notes)
        }
        lines.append("是否前往 GitHub 下载更新？")
        alert.informativeText = lines.joined(separator: "\n\n")
        alert.addButton(withTitle: "下载更新")
        alert.addButton(withTitle: "打开发布页")
        alert.addButton(withTitle: "稍后")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            openDownload(for: manifest)
        case .alertSecondButtonReturn:
            openReleasePage(for: manifest)
        default:
            UserDefaults.standard.set(manifest.normalizedVersion, forKey: Self.dismissedVersionKey)
        }
    }

    private func presentUpToDateAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "已是最新版本"
        alert.informativeText = "当前版本：v\(currentVersion)"
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func presentFailureAlert(message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "暂时无法检查更新"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}

private enum UpdateCheckError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case invalidManifest

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "GitHub 返回了无效响应。"
        case .httpStatus(let statusCode):
            if statusCode == 404 {
                return "GitHub 上还没有发布版本信息（version.json）。"
            }
            return "GitHub 返回错误（HTTP \(statusCode)）。"
        case .invalidManifest:
            return "version.json 格式不正确。"
        }
    }
}
