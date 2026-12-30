import AppKit
import Foundation
import MRunCore

@MainActor
final class UpdateController: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case downloading(ReleaseManifest, progress: Double?)
        case installing(ReleaseManifest)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheckedAt: Date?
    @Published var autoUpdateEnabled = true {
        didSet {
            guard oldValue != autoUpdateEnabled, autoUpdateEnabled else { return }
            scheduleAutomaticCheck()
        }
    }

    let currentVersion: String
    var prepareForRelaunch: (@MainActor () -> Void)?
    var disableAutoUpdate: (@MainActor () -> Void)?

    private let manifestURL: URL
    private let session: URLSession
    private var automaticCheckTask: Task<Void, Never>?
    private var activeDownloadSession: URLSession?
    private var deferredVersion: String?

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
                if self.autoUpdateEnabled {
                    await self.checkForUpdates(userInitiated: false)
                }
                try? await Task.sleep(for: Self.automaticCheckInterval)
            }
        }
    }

    private func scheduleAutomaticCheck() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, self.autoUpdateEnabled, !self.isBusy else { return }
            await self.checkForUpdates(userInitiated: false)
        }
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard !isBusy else { return }
        if !userInitiated && !autoUpdateEnabled { return }

        state = .checking
        do {
            let manifest = try await fetchManifest()
            lastCheckedAt = Date()

            if manifest.isNewer(than: currentVersion) {
                if !userInitiated {
                    guard autoUpdateEnabled else {
                        state = .idle
                        return
                    }
                    if deferredVersion == manifest.normalizedVersion {
                        state = .idle
                        return
                    }
                }
                switch presentUpdatePrompt(for: manifest) {
                case .updateNow:
                    await downloadAndInstall(manifest)
                case .later:
                    deferredVersion = manifest.normalizedVersion
                    state = .idle
                case .neverRemind:
                    deferredVersion = manifest.normalizedVersion
                    autoUpdateEnabled = false
                    disableAutoUpdate?()
                    state = .idle
                }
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

    private func downloadAndInstall(_ manifest: ReleaseManifest) async {
        state = .downloading(manifest, progress: nil)
        do {
            let prepared = try await prepareUpdate(manifest: manifest)
            state = .installing(manifest)
            prepareForRelaunch?()
            try launchSwap(prepared)
            NSApp.terminate(nil)
        } catch {
            let message = errorMessage(error)
            state = .failed(message)
            presentFailureAlert(
                title: "自动更新失败",
                message: "\(message)\n\n可以前往 GitHub Releases 手动下载安装。"
            )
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

        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            throw UpdateCheckError.notAppBundle
        }
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "dev.mrun.desktop"

        var request = URLRequest(
            url: downloadURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 120
        )
        request.setValue("mrun/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (tempURL, response) = try await downloadUpdate(from: request)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdateCheckError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw UpdateCheckError.downloadStatus(httpResponse.statusCode)
        }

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

    private func downloadUpdate(from request: URLRequest) async throws -> (URL, URLResponse) {
        defer {
            activeDownloadSession?.finishTasksAndInvalidate()
            activeDownloadSession = nil
        }

        return try await withCheckedThrowingContinuation { continuation in
            let delegate = UpdateDownloadDelegate(
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self,
                              case .downloading(let manifest, _) = self.state else {
                            return
                        }
                        self.state = .downloading(manifest, progress: progress)
                    }
                },
                onFinish: { result in
                    continuation.resume(with: result)
                }
            )
            let downloadSession = URLSession(
                configuration: .ephemeral,
                delegate: delegate,
                delegateQueue: nil
            )
            activeDownloadSession = downloadSession
            downloadSession.downloadTask(with: request).resume()
        }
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
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentUpdatePrompt(for manifest: ReleaseManifest) -> UpdatePromptChoice {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "发现新版本 v\(manifest.normalizedVersion)"

        var lines: [String] = []
        if let notes = manifest.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            lines.append(notes)
        }
        lines.append("当前版本 v\(currentVersion)。")
        lines.append("是否立即下载并安装？下载过程会显示进度，安装完成后 mrun 会自动重启并恢复运行中的服务。")
        alert.informativeText = lines.joined(separator: "\n\n")

        alert.addButton(withTitle: "立即更新")
        alert.addButton(withTitle: "稍后")
        if autoUpdateEnabled {
            alert.addButton(withTitle: "不再提醒")
        }
        NSApp.activate(ignoringOtherApps: true)

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .updateNow
        case .alertThirdButtonReturn:
            return .neverRemind
        default:
            return .later
        }
    }

    private func presentFailureAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

private enum UpdatePromptChoice {
    case updateNow
    case later
    case neverRemind
}

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double?) -> Void
    private let onFinish: @Sendable (Result<(URL, URLResponse), Error>) -> Void
    private var finished = false

    init(
        onProgress: @escaping @Sendable (Double?) -> Void,
        onFinish: @escaping @Sendable (Result<(URL, URLResponse), Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else {
            onProgress(nil)
            return
        }
        let value = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        onProgress(min(max(value, 0), 1))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard !finished else { return }
        guard let response = downloadTask.response else {
            finish(.failure(UpdateCheckError.invalidResponse))
            return
        }
        let copyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-update-\(UUID().uuidString).zip")
        do {
            try FileManager.default.copyItem(at: location, to: copyURL)
            finish(.success((copyURL, response)))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard !finished else { return }
        if let error {
            finish(.failure(error))
        } else {
            finish(.failure(UpdateCheckError.invalidResponse))
        }
    }

    private func finish(_ result: Result<(URL, URLResponse), Error>) {
        guard !finished else { return }
        finished = true
        onFinish(result)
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
