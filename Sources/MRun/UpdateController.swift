import AppKit
import Foundation
import MRunCore

struct UpdateLogEntry: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let version: String?
    let title: String
    let detail: String?

    init(date: Date = Date(), version: String? = nil, title: String, detail: String? = nil) {
        self.id = UUID()
        self.date = date
        self.version = version
        self.title = title
        self.detail = detail
    }
}

enum UpdatePromptChoice: Equatable, Sendable {
    case updateNow
    case later
    case neverRemind
}

@MainActor
final class UpdateController: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case downloading(ReleaseManifest, progress: Double?)
        case paused(ReleaseManifest, progress: Double?)
        case downloadFailed(ReleaseManifest, message: String)
        case installing(ReleaseManifest)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheckedAt: Date?
    @Published private(set) var history: [UpdateLogEntry] = []
    @Published private(set) var latestManifest: ReleaseManifest?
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
    private let manifestLoader: (() async throws -> ReleaseManifest)?
    private let promptHandler: ((ReleaseManifest, Bool) -> UpdatePromptChoice)?
    private let userDefaults: UserDefaults
    private let downloadSessionConfiguration: URLSessionConfiguration
    private let appBundleURL: URL
    private let bundleIdentifier: String
    private var automaticCheckTask: Task<Void, Never>?
    private var activeDownloadSession: URLSession?
    private var activeDownloadTask: URLSessionDownloadTask?
    private var pendingManifest: ReleaseManifest?
    private var resumeData: Data?
    private var lastProgress: Double?
    private var cancelRequested = false
    private var downloadGeneration = 0
    private var deferredVersion: String?

    private static let automaticCheckInterval: Duration = .seconds(6 * 60 * 60)
    private static let lastCheckedKey = "mrun.update.lastCheckedAt"
    private static let historyKey = "mrun.update.history"

    init(
        currentVersion: String = AppMetadata.currentVersion,
        manifestURL: URL = AppMetadata.versionManifestURL,
        session: URLSession = .shared,
        userDefaults: UserDefaults = .standard,
        manifestLoader: (() async throws -> ReleaseManifest)? = nil,
        promptHandler: ((ReleaseManifest, Bool) -> UpdatePromptChoice)? = nil,
        downloadSessionConfiguration: URLSessionConfiguration = .ephemeral,
        appBundleURL: URL = Bundle.main.bundleURL,
        bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "dev.mrun.desktop"
    ) {
        self.currentVersion = currentVersion
        self.manifestURL = manifestURL
        self.session = session
        self.userDefaults = userDefaults
        self.manifestLoader = manifestLoader
        self.promptHandler = promptHandler
        self.downloadSessionConfiguration = downloadSessionConfiguration
        self.appBundleURL = appBundleURL
        self.bundleIdentifier = bundleIdentifier
        self.lastCheckedAt = userDefaults.object(forKey: Self.lastCheckedKey) as? Date
        if let data = userDefaults.data(forKey: Self.historyKey),
           let entries = try? JSONDecoder().decode([UpdateLogEntry].self, from: data) {
            self.history = entries
        }
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing:
            return true
        case .idle, .upToDate, .paused, .downloadFailed, .failed:
            return false
        }
    }

    var hasPendingDownload: Bool {
        switch state {
        case .paused, .downloadFailed:
            return true
        default:
            return false
        }
    }

    func startAutomaticChecks() {
        guard automaticCheckTask == nil else { return }
        automaticCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            while !Task.isCancelled {
                guard let self else { return }
                if self.autoUpdateEnabled, !self.isBusy, !self.hasPendingDownload {
                    await self.checkForUpdates(userInitiated: false)
                }
                try? await Task.sleep(for: Self.automaticCheckInterval)
            }
        }
    }

    private func scheduleAutomaticCheck() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, self.autoUpdateEnabled, !self.isBusy, !self.hasPendingDownload else { return }
            await self.checkForUpdates(userInitiated: false)
        }
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard !isBusy else { return }
        if !userInitiated && !autoUpdateEnabled { return }

        state = .checking
        do {
            let manifest = try await loadManifest()
            markChecked()

            if manifest.isNewer(than: currentVersion) {
                latestManifest = manifest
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
                record(
                    title: L10n.t("发现新版本 v\(manifest.normalizedVersion)", "New version v\(manifest.normalizedVersion) found"),
                    detail: manifest.notes,
                    version: manifest.normalizedVersion
                )
                switch prompt(for: manifest) {
                case .updateNow:
                    await downloadAndInstall(manifest)
                case .later:
                    deferredVersion = manifest.normalizedVersion
                    record(
                        title: L10n.t("稍后提醒 v\(manifest.normalizedVersion)", "Remind later for v\(manifest.normalizedVersion)"),
                        version: manifest.normalizedVersion
                    )
                    state = .idle
                case .neverRemind:
                    deferredVersion = manifest.normalizedVersion
                    autoUpdateEnabled = false
                    disableAutoUpdate?()
                    record(
                        title: L10n.t("不再提醒 v\(manifest.normalizedVersion)，已关闭自动更新", "Ignored v\(manifest.normalizedVersion); auto update disabled"),
                        version: manifest.normalizedVersion
                    )
                    state = .idle
                }
            } else {
                state = .upToDate
                record(title: L10n.t("已是最新版本 v\(currentVersion)", "Up to date v\(currentVersion)"))
                if userInitiated {
                    presentUpToDateAlert()
                }
            }
        } catch {
            markChecked()
            let message = errorMessage(error)
            state = .failed(message)
            record(
                title: L10n.t("检查更新失败", "Update check failed"),
                detail: message
            )
            if userInitiated {
                presentFailureAlert(
                    title: L10n.t("暂时无法检查更新", "Unable to check for updates"),
                    message: message
                )
            }
        }
    }

    func cancelDownload() {
        guard case .downloading(let manifest, let progress) = state else { return }
        cancelRequested = true
        lastProgress = progress
        let generation = downloadGeneration
        state = .paused(manifest, progress: progress)
        record(
            title: L10n.t("已暂停下载 v\(manifest.normalizedVersion)", "Download paused for v\(manifest.normalizedVersion)"),
            detail: L10n.t("可继续下载或放弃。", "You can resume or discard the download."),
            version: manifest.normalizedVersion
        )
        let task = activeDownloadTask
        task?.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor [weak self] in
                guard let self, self.downloadGeneration == generation else { return }
                if let data {
                    self.resumeData = data
                }
                self.activeDownloadTask = nil
                self.activeDownloadSession?.finishTasksAndInvalidate()
                self.activeDownloadSession = nil
            }
        })
    }

    func retryDownload() {
        guard let manifest = pendingManifest, !isBusy else { return }
        if resumeData == nil {
            lastProgress = nil
        }
        Task { [weak self] in
            await self?.downloadAndInstall(manifest)
        }
    }

    func discardPendingDownload() {
        guard !isBusy else { return }
        resumeData = nil
        lastProgress = nil
        pendingManifest = nil
        state = .idle
    }

    private func downloadAndInstall(_ manifest: ReleaseManifest) async {
        pendingManifest = manifest
        cancelRequested = false
        downloadGeneration += 1
        let generation = downloadGeneration
        state = .downloading(manifest, progress: lastProgress)
        record(
            title: L10n.t("开始下载 v\(manifest.normalizedVersion)", "Downloading v\(manifest.normalizedVersion)"),
            detail: resumeData != nil ? L10n.t("从断点继续下载。", "Resuming download.") : nil,
            version: manifest.normalizedVersion
        )
        do {
            let prepared = try await prepareUpdate(manifest: manifest, generation: generation)
            guard generation == downloadGeneration else { return }
            resumeData = nil
            lastProgress = nil
            state = .installing(manifest)
            record(
                title: L10n.t("正在安装 v\(manifest.normalizedVersion)", "Installing v\(manifest.normalizedVersion)"),
                version: manifest.normalizedVersion
            )
            prepareForRelaunch?()
            try launchSwap(prepared)
            NSApp.terminate(nil)
        } catch {
            guard generation == downloadGeneration else { return }
            if cancelRequested {
                cancelRequested = false
                return
            }
            let message = errorMessage(error)
            if resumeData == nil {
                lastProgress = nil
            }
            state = .downloadFailed(manifest, message: message)
            record(
                title: L10n.t("下载失败 v\(manifest.normalizedVersion)", "Download failed for v\(manifest.normalizedVersion)"),
                detail: message,
                version: manifest.normalizedVersion
            )
        }
    }

    private func prepareUpdate(
        manifest: ReleaseManifest,
        generation: Int
    ) async throws -> PreparedUpdate {
        guard let downloadURL = manifest.download else {
            throw UpdateCheckError.missingDownloadURL
        }
        guard let checksum = manifest.sha256?.trimmingCharacters(in: .whitespacesAndNewlines),
              checksum.count == 64,
              checksum.allSatisfy(\.isHexDigit) else {
            throw UpdateCheckError.missingChecksum
        }

        let appURL = appBundleURL
        guard appURL.pathExtension == "app" else {
            throw UpdateCheckError.notAppBundle
        }

        var request = URLRequest(
            url: downloadURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 120
        )
        request.setValue("mrun/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let usedResume = resumeData != nil
        let (tempURL, response): (URL, URLResponse)
        do {
            (tempURL, response) = try await downloadUpdate(
                from: request,
                resumeData: resumeData,
                generation: generation
            )
        } catch {
            if usedResume, !cancelRequested {
                resumeData = nil
                lastProgress = nil
                (tempURL, response) = try await downloadUpdate(
                    from: request,
                    resumeData: nil,
                    generation: generation
                )
            } else {
                throw error
            }
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdateCheckError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw UpdateCheckError.downloadStatus(httpResponse.statusCode)
        }

        let expectedBundleIdentifier = bundleIdentifier
        return try await Task.detached(priority: .userInitiated) {
            try UpdateInstaller.prepare(
                zipURL: tempURL,
                expectedSHA256: checksum,
                manifestVersion: manifest.normalizedVersion,
                appURL: appURL,
                expectedBundleIdentifier: expectedBundleIdentifier
            )
        }.value
    }

    private func downloadUpdate(
        from request: URLRequest,
        resumeData: Data?,
        generation: Int
    ) async throws -> (URL, URLResponse) {
        activeDownloadSession?.finishTasksAndInvalidate()
        activeDownloadSession = nil
        activeDownloadTask = nil

        return try await withCheckedThrowingContinuation { continuation in
            let delegate = UpdateDownloadDelegate(
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.downloadGeneration == generation,
                              case .downloading(let manifest, _) = self.state else {
                            return
                        }
                        self.lastProgress = progress
                        self.state = .downloading(manifest, progress: progress)
                    }
                },
                onResumeData: { [weak self] data in
                    Task { @MainActor [weak self] in
                        guard let self, self.downloadGeneration == generation else { return }
                        self.resumeData = data
                    }
                },
                onFinish: { result in
                    continuation.resume(with: result)
                }
            )
            let downloadSession = URLSession(
                configuration: downloadSessionConfiguration,
                delegate: delegate,
                delegateQueue: nil
            )
            activeDownloadSession = downloadSession
            let task: URLSessionDownloadTask
            if let resumeData {
                task = downloadSession.downloadTask(withResumeData: resumeData)
            } else {
                task = downloadSession.downloadTask(with: request)
            }
            activeDownloadTask = task
            task.resume()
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

    private func loadManifest() async throws -> ReleaseManifest {
        if let manifestLoader {
            return try await manifestLoader()
        }
        return try await fetchManifest()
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

    private func markChecked() {
        let now = Date()
        lastCheckedAt = now
        userDefaults.set(now, forKey: Self.lastCheckedKey)
    }

    private func record(title: String, detail: String? = nil, version: String? = nil) {
        history.insert(
            UpdateLogEntry(version: version, title: title, detail: detail),
            at: 0
        )
        if history.count > 50 {
            history.removeLast(history.count - 50)
        }
        if let data = try? JSONEncoder().encode(history) {
            userDefaults.set(data, forKey: Self.historyKey)
        }
    }

    private func prompt(for manifest: ReleaseManifest) -> UpdatePromptChoice {
        if let promptHandler {
            return promptHandler(manifest, autoUpdateEnabled)
        }
        return presentUpdatePrompt(for: manifest)
    }

    private func errorMessage(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func presentUpToDateAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.t("已是最新版本", "You're up to date")
        alert.informativeText = L10n.t("当前版本：v\(currentVersion)", "Current version: v\(currentVersion)")
        alert.addButton(withTitle: L10n.t("好", "OK"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentUpdatePrompt(for manifest: ReleaseManifest) -> UpdatePromptChoice {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.t(
            "发现新版本 v\(manifest.normalizedVersion)",
            "New version v\(manifest.normalizedVersion) available"
        )

        var lines: [String] = []
        if let notes = manifest.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            lines.append(L10n.t("更新内容：", "Release notes:"))
            lines.append(notes)
        }
        lines.append(L10n.t("当前版本 v\(currentVersion)。", "Current version v\(currentVersion)."))
        lines.append(
            L10n.t(
                "是否立即下载并安装？下载过程会显示进度，安装完成后 mrun 会自动重启并恢复运行中的服务。",
                "Download and install now? Progress is shown while downloading, and mrun restarts with running services restored."
            )
        )
        alert.informativeText = lines.joined(separator: "\n\n")

        alert.addButton(withTitle: L10n.t("立即更新", "Update Now"))
        alert.addButton(withTitle: L10n.t("稍后", "Later"))
        if autoUpdateEnabled {
            alert.addButton(withTitle: L10n.t("不再提醒", "Don't Remind"))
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
        alert.addButton(withTitle: L10n.t("好", "OK"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double?) -> Void
    private let onResumeData: @Sendable (Data) -> Void
    private let onFinish: @Sendable (Result<(URL, URLResponse), Error>) -> Void
    private var finished = false

    init(
        onProgress: @escaping @Sendable (Double?) -> Void,
        onResumeData: @escaping @Sendable (Data) -> Void,
        onFinish: @escaping @Sendable (Result<(URL, URLResponse), Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onResumeData = onResumeData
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
        didResumeAtOffset fileOffset: Int64,
        expectedTotalBytes: Int64
    ) {
        guard expectedTotalBytes > 0 else {
            onProgress(nil)
            return
        }
        onProgress(min(max(Double(fileOffset) / Double(expectedTotalBytes), 0), 1))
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
            if let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                onResumeData(data)
            }
            if (error as NSError).code == NSURLErrorCancelled {
                finish(.failure(UpdateCheckError.cancelled))
            } else {
                finish(.failure(error))
            }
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

enum UpdateCheckError: LocalizedError, Equatable {
    case invalidResponse
    case httpStatus(Int)
    case downloadStatus(Int)
    case invalidManifest
    case missingDownloadURL
    case missingChecksum
    case notAppBundle
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return L10n.t("GitHub 返回了无效响应。", "GitHub returned an invalid response.")
        case .httpStatus(let statusCode):
            if statusCode == 404 {
                return L10n.t(
                    "GitHub 上还没有发布版本信息（version.json）。",
                    "No release manifest (version.json) found on GitHub."
                )
            }
            return L10n.t("GitHub 返回错误（HTTP \(statusCode)）。", "GitHub returned HTTP \(statusCode).")
        case .downloadStatus(let statusCode):
            return L10n.t("下载更新失败（HTTP \(statusCode)）。", "Update download failed (HTTP \(statusCode)).")
        case .invalidManifest:
            return L10n.t("version.json 格式不正确。", "version.json is malformed.")
        case .missingDownloadURL:
            return L10n.t("版本信息缺少下载地址。", "Release manifest is missing the download URL.")
        case .missingChecksum:
            return L10n.t("版本信息缺少 SHA-256 校验值。", "Release manifest is missing the SHA-256 checksum.")
        case .notAppBundle:
            return L10n.t("当前不是从 mrun.app 运行，无法自动更新。", "Auto update requires running from mrun.app.")
        case .cancelled:
            return L10n.t("下载已取消。", "Download cancelled.")
        }
    }
}
