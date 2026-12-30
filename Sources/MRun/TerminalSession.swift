import AppKit
import CoreText
import Foundation
import MRunCore
import SwiftTerm

enum SessionStatus: Equatable {
    case idle
    case running
    case stopping
    case failed(String)

    var isActive: Bool {
        self == .running || self == .stopping
    }

    var label: String {
        switch self {
        case .idle:
            return L10n.t("未运行", "Idle")
        case .running:
            return L10n.t("运行中", "Running")
        case .stopping:
            return L10n.t("正在停止", "Stopping")
        case .failed(let message):
            return message
        }
    }
}

@MainActor
final class TerminalRegistry {
    static let shared = TerminalRegistry()

    private final class WeakSession {
        weak var value: TerminalSession?

        init(_ value: TerminalSession) {
            self.value = value
        }
    }

    private var sessions: [WeakSession] = []

    private init() {}

    func register(_ session: TerminalSession) {
        sessions.removeAll { $0.value == nil }
        sessions.append(WeakSession(session))
    }

    func terminateAllSynchronously() {
        let active = sessions.compactMap(\.value).filter(\.isActive)
        guard !active.isEmpty else { return }

        for session in active {
            session.sendTerminationSignal()
        }
        usleep(200_000)
        for session in active {
            session.sendForceKillSignal()
        }
    }
}

struct SessionOptions: Equatable, Sendable {
    var fontFamily: String?
    var fontSize: Int = AppConfig.defaultTerminalFontSize
    var lineHeight: Double = AppConfig.defaultTerminalLineHeight
    var letterSpacing: Double = AppConfig.defaultTerminalLetterSpacing
    var ligatures: Bool = true
    var copyOnSelect: Bool = false
    var pasteConfirmation: Bool = false
    var loggingEnabled: Bool = false
    var autoOpenBrowserOnPort: Bool = false
    var notifyOnCrash: Bool = true
    var resourceAlertsEnabled: Bool = true
    var cpuAlertThreshold: Double = AppConfig.defaultCPUAlertThreshold
    var memoryAlertThresholdMB: Double = AppConfig.defaultMemoryAlertThresholdMB

    init(config: AppConfig = AppConfig()) {
        fontFamily = config.terminalFontFamily
        fontSize = config.effectiveTerminalFontSize
        lineHeight = config.effectiveTerminalLineHeight
        letterSpacing = config.effectiveTerminalLetterSpacing
        ligatures = config.terminalLigatures
        copyOnSelect = config.copyOnSelect
        pasteConfirmation = config.pasteConfirmation
        loggingEnabled = config.terminalLoggingEnabled
        autoOpenBrowserOnPort = config.autoOpenBrowserOnPort
        notifyOnCrash = config.notifyOnCrash
        resourceAlertsEnabled = config.resourceAlertsEnabled
        cpuAlertThreshold = config.effectiveCPUAlertThreshold
        memoryAlertThresholdMB = config.effectiveMemoryAlertThresholdMB
    }
}

@MainActor
final class TerminalSession: NSObject, ObservableObject, LocalProcessTerminalViewDelegate, NSMenuDelegate {
    @Published private(set) var status: SessionStatus = .idle
    @Published private(set) var pid: pid_t?
    @Published private(set) var startedAt: Date?
    @Published private(set) var metrics: SessionMetrics = .empty
    @Published private(set) var resourceHistory: [ResourceSample] = []
    @Published private(set) var portConflict: PortConflictDetector.Conflict?
    @Published private(set) var searchMatchIndex: Int = 0
    @Published private(set) var searchMatchTotal: Int = 0
    @Published private(set) var cpuAlertActive = false
    @Published private(set) var memoryAlertActive = false
    @Published private(set) var logFileURL: URL?

    private(set) var service: Service
    private(set) var workspaceName: String
    private(set) var workspaceEnvironment: [EnvironmentEntry]
    let terminalView: MRunTerminalView

    private var pendingRestart = false
    private var stopRequested = false
    private var escalationTask: Task<Void, Never>?
    private var metricsTask: Task<Void, Never>?
    private var outputFlushTask: Task<Void, Never>?
    private var theme: TerminalTheme
    private var backgroundOpacity: Double?
    private var options: SessionOptions
    private var lastLoggedLength = 0
    private var lastConflictSignature: String?
    private var hasAutoOpenedBrowser = false
    private var lastAlertAt: [String: Date] = [:]
    private var searchQuery = ""
    private var searchCaseSensitive = false

    var isActive: Bool {
        status.isActive
    }

    init(
        service: Service,
        workspaceName: String = "",
        workspaceEnvironment: [EnvironmentEntry] = [],
        theme: TerminalTheme,
        fontSize: Int? = nil,
        backgroundOpacity: Double? = nil,
        options: SessionOptions = SessionOptions()
    ) {
        var resolvedOptions = options
        if let fontSize {
            resolvedOptions.fontSize = fontSize
        }
        self.service = service
        self.workspaceName = workspaceName
        self.workspaceEnvironment = workspaceEnvironment
        self.theme = theme
        self.backgroundOpacity = backgroundOpacity
        self.options = resolvedOptions
        self.terminalView = MRunTerminalView(frame: .zero)
        super.init()

        terminalView.processDelegate = self
        applyTheme(theme, backgroundOpacity: backgroundOpacity)
        applyOptions(resolvedOptions)
        buildContextMenu()
        terminalView.feed(text: welcomeText())
        terminalView.setProcessOutputHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleOutputFlush()
            }
        }
        TerminalRegistry.shared.register(self)
    }

    func update(
        service: Service,
        workspaceName: String,
        workspaceEnvironment: [EnvironmentEntry]
    ) {
        let wasEnabled = self.service.enabled
        self.service = service
        self.workspaceName = workspaceName
        self.workspaceEnvironment = workspaceEnvironment
        if wasEnabled && !service.enabled {
            stop()
        }
    }

    func applyOptions(_ options: SessionOptions) {
        self.options = options
        let size = min(
            max(options.fontSize, AppConfig.minimumTerminalFontSize),
            AppConfig.maximumTerminalFontSize
        )
        terminalView.font = Self.makeFont(
            family: options.fontFamily,
            size: CGFloat(size),
            letterSpacing: options.letterSpacing,
            ligatures: options.ligatures
        )
        terminalView.lineSpacing = CGFloat(
            min(
                max(options.lineHeight, AppConfig.minimumTerminalLineHeight),
                AppConfig.maximumTerminalLineHeight
            )
        )
        terminalView.copyOnSelect = options.copyOnSelect ? .clipboard : .off
        terminalView.pasteConfirmationEnabled = options.pasteConfirmation
        if options.loggingEnabled {
            prepareLogFileIfNeeded()
        } else {
            logFileURL = nil
        }
    }

    func applyFontSize(_ size: Int) {
        var next = options
        next.fontSize = size
        applyOptions(next)
    }

    static func makeFont(
        family: String?,
        size: CGFloat,
        letterSpacing: Double,
        ligatures: Bool
    ) -> NSFont {
        let base: NSFont
        if let family, !family.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let named = NSFont(name: family, size: size) {
            base = named
        } else {
            base = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }

        var descriptor = base.fontDescriptor
        let feature: [NSFontDescriptor.FeatureKey: Any] = [
            .typeIdentifier: NSNumber(value: kLigaturesType),
            .selectorIdentifier: NSNumber(
                value: ligatures ? kCommonLigaturesOnSelector : kCommonLigaturesOffSelector
            ),
        ]
        descriptor = descriptor.addingAttributes([.featureSettings: [feature]])

        if abs(letterSpacing) > 0.001, size > 0 {
            let scale = max(0.5, 1 + CGFloat(letterSpacing) / size)
            var transform = AffineTransform.identity
            transform.scale(x: scale, y: 1)
            descriptor = descriptor.withMatrix(transform)
        }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    func applyTheme(_ theme: TerminalTheme, backgroundOpacity: Double? = nil) {
        self.theme = theme
        self.backgroundOpacity = backgroundOpacity

        let opacity: Double
        if let resolved = theme.resolvedPalette {
            let configured = backgroundOpacity ?? Double(resolved.palette.background.alphaComponent)
            opacity = min(max(configured, 0), 1)
            let palette = resolved.palette.applying(backgroundOpacity: opacity)
            terminalView.nativeForegroundColor = palette.foreground
            terminalView.nativeBackgroundColor = palette.background
            terminalView.installColors(palette.ansi)
            terminalView.caretColor = palette.cursor
            terminalView.selectedTextBackgroundColor = palette.selectionBackground
            terminalView.selectedTextForegroundColor = palette.selectionForeground
        } else {
            let configured = backgroundOpacity ?? 1
            opacity = min(max(configured, 0), 1)
            terminalView.configureNativeColors()
            terminalView.installColors(SwiftTerm.Color.terminalAppColors)
            terminalView.caretColor = .textColor
            terminalView.selectedTextBackgroundColor = .selectedTextBackgroundColor
            terminalView.selectedTextForegroundColor = .selectedTextColor
            if opacity < 0.999 {
                terminalView.nativeBackgroundColor = terminalView.nativeBackgroundColor
                    .withAlphaComponent(opacity)
            }
        }
        terminalView.translucentCellBackgrounds = opacity < 0.999
    }

    func start() {
        guard !isActive else { return }
        startNow()
    }

    func restart() {
        guard isActive else {
            startNow()
            return
        }

        pendingRestart = true
        stopRequested = true
        status = .stopping
        terminalView.feed(
            text: "\r\n\u{001B}[33m[mrun] \(L10n.t("正在重启", "Restarting")) \(service.name)…\u{001B}[0m\r\n"
        )
        sendTerminationSignal()
        scheduleEscalation()
    }

    func stop() {
        pendingRestart = false
        stopRequested = true
        guard isActive else {
            status = .idle
            return
        }

        status = .stopping
        terminalView.feed(
            text: "\r\n\u{001B}[33m[mrun] \(L10n.t("正在停止", "Stopping")) \(service.name)…\u{001B}[0m\r\n"
        )
        sendTerminationSignal()
        scheduleEscalation()
    }

    func sendTerminationSignal() {
        signalProcessGroup(SIGTERM)
    }

    func sendForceKillSignal() {
        guard isActive else { return }
        signalProcessGroup(SIGKILL)
    }

    func shutdownSynchronously() {
        escalationTask?.cancel()
        metricsTask?.cancel()
        outputFlushTask?.cancel()
        pendingRestart = false
        stopRequested = true
        guard isActive else { return }

        status = .stopping
        signalProcessGroup(SIGTERM)
        usleep(180_000)
        signalProcessGroup(SIGKILL)
    }

    // MARK: - Terminal actions

    func clearTerminal() {
        terminalView.feed(text: "\u{001B}[2J\u{001B}[H\u{001B}[3J")
        terminalView.clearScrollback()
        clearSearch()
    }

    @discardableResult
    func copyLogToPasteboard() -> Bool {
        let text = currentPlainText()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return true
    }

    func search(_ query: String, caseSensitive: Bool) {
        searchQuery = query
        searchCaseSensitive = caseSensitive
        guard !query.isEmpty else {
            clearSearch()
            return
        }
        let options = SearchOptions(caseSensitive: caseSensitive, regex: false, wholeWord: false)
        _ = terminalView.findNext(query, options: options)
        updateSearchSummary(options: options)
    }

    func findNextMatch() {
        guard !searchQuery.isEmpty else { return }
        let options = SearchOptions(caseSensitive: searchCaseSensitive, regex: false, wholeWord: false)
        _ = terminalView.findNext(searchQuery, options: options)
        updateSearchSummary(options: options)
    }

    func findPreviousMatch() {
        guard !searchQuery.isEmpty else { return }
        let options = SearchOptions(caseSensitive: searchCaseSensitive, regex: false, wholeWord: false)
        _ = terminalView.findPrevious(searchQuery, options: options)
        updateSearchSummary(options: options)
    }

    func clearSearch() {
        searchQuery = ""
        searchMatchIndex = 0
        searchMatchTotal = 0
        terminalView.clearSearch()
    }

    private func updateSearchSummary(options: SearchOptions) {
        let summary = terminalView.searchMatchSummary(searchQuery, options: options)
        searchMatchIndex = summary.index
        searchMatchTotal = summary.total
    }

    // MARK: - Context menu

    private func buildContextMenu() {
        let menu = NSMenu()
        menu.delegate = self
        terminalView.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let hasSelection = !(terminalView.getSelection() ?? "").isEmpty

        addMenuItem(
            to: menu,
            title: L10n.t("复制", "Copy"),
            action: #selector(copySelectionFromMenu),
            enabled: hasSelection
        )
        addMenuItem(
            to: menu,
            title: L10n.t("粘贴", "Paste"),
            action: #selector(pasteFromMenu),
            enabled: true
        )
        addMenuItem(
            to: menu,
            title: L10n.t("全选", "Select All"),
            action: #selector(selectAllFromMenu),
            enabled: true
        )
        menu.addItem(.separator())
        addMenuItem(
            to: menu,
            title: L10n.t("查找…", "Find…"),
            action: #selector(findFromMenu),
            enabled: true
        )
        addMenuItem(
            to: menu,
            title: L10n.t("清屏", "Clear"),
            action: #selector(clearFromMenu),
            enabled: true
        )
        addMenuItem(
            to: menu,
            title: L10n.t("复制服务日志", "Copy Service Log"),
            action: #selector(copyLogFromMenu),
            enabled: true
        )
        menu.addItem(.separator())
        addMenuItem(
            to: menu,
            title: L10n.t("在 Finder 中打开目录", "Reveal in Finder"),
            action: #selector(revealDirectoryFromMenu),
            enabled: true
        )
    }

    private func addMenuItem(to menu: NSMenu, title: String, action: Selector, enabled: Bool) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        menu.addItem(item)
    }

    @objc private func copySelectionFromMenu() {
        terminalView.copy(self)
    }

    @objc private func pasteFromMenu() {
        terminalView.paste(self)
    }

    @objc private func selectAllFromMenu() {
        terminalView.selectAll(self)
    }

    @objc private func findFromMenu() {
        NotificationCenter.default.post(name: .mrunSearchTerminal, object: nil)
    }

    @objc private func clearFromMenu() {
        clearTerminal()
    }

    @objc private func copyLogFromMenu() {
        _ = copyLogToPasteboard()
    }

    @objc private func revealDirectoryFromMenu() {
        let directory = NSString(string: service.directory).expandingTildeInPath
        NSWorkspace.shared.open(URL(fileURLWithPath: directory, isDirectory: true))
    }

    // MARK: - Launching

    private func startNow() {
        escalationTask?.cancel()
        escalationTask = nil
        pendingRestart = false
        stopRequested = false
        metricsTask?.cancel()
        metricsTask = nil
        outputFlushTask?.cancel()
        outputFlushTask = nil
        pid = nil
        metrics = .empty
        resourceHistory = []
        portConflict = nil
        lastConflictSignature = nil
        cpuAlertActive = false
        memoryAlertActive = false
        hasAutoOpenedBrowser = false
        lastLoggedLength = 0
        lastAlertAt = [:]
        clearSearch()

        let directory = NSString(string: service.directory).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            fail("\(L10n.t("目录不存在", "Directory not found"))：\(directory)")
            return
        }

        let command = service.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            fail(L10n.t("命令为空", "Command is empty"))
            return
        }

        terminalView.feed(
            text: "\r\n\u{001B}[36m[mrun] ▶ \(command)\u{001B}[0m\r\n"
        )
        if options.loggingEnabled {
            prepareLogFileIfNeeded()
            appendLog(
                "\n\n===== \(ISO8601DateFormatter().string(from: Date())) · \(service.name) · \(command) =====\n"
            )
        }
        status = .running
        startedAt = Date()

        let script = "setopt no_monitor\n\(command)"
        terminalView.startProcess(
            executable: "/bin/zsh",
            args: ["-ilc", script],
            environment: TerminalRuntime.environment(
                workspaceEnvironment: workspaceEnvironment,
                serviceEnvironment: service.environment
            ),
            currentDirectory: directory
        )
        applyTheme(theme, backgroundOpacity: backgroundOpacity)

        let launchedPID = terminalView.process.shellPid
        if launchedPID > 0 {
            pid = launchedPID
            startMetricsSampler(processGroupID: launchedPID)
        }
    }

    private func fail(_ message: String) {
        metricsTask?.cancel()
        metricsTask = nil
        status = .failed(message)
        pid = nil
        startedAt = nil
        metrics = .empty
        terminalView.feed(text: "\r\n\u{001B}[31m[mrun] \(message)\u{001B}[0m\r\n")
    }

    private func startMetricsSampler(processGroupID: pid_t) {
        metricsTask?.cancel()
        metricsTask = Task { [weak self] in
            while !Task.isCancelled {
                let sample = await ProcessMetricsSampler.sample(processGroupID: processGroupID)
                guard let self,
                      !Task.isCancelled,
                      self.pid == processGroupID,
                      self.isActive else {
                    return
                }
                self.handleMetrics(sample)
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func handleMetrics(_ sample: SessionMetrics) {
        metrics = sample
        let resourceSample = ResourceSample(
            timestamp: Date(),
            cpuPercent: sample.cpuPercent,
            memoryBytes: sample.memoryBytes
        )
        resourceHistory.append(resourceSample)
        if resourceHistory.count > 120 {
            resourceHistory.removeFirst(resourceHistory.count - 120)
        }

        if options.autoOpenBrowserOnPort, !hasAutoOpenedBrowser,
           let port = sample.listeningPorts.first(where: { ![9229, 9230].contains($0) }),
           let url = RuntimeFormat.localhostURL(for: port) {
            hasAutoOpenedBrowser = true
            NSWorkspace.shared.open(url)
        }

        guard options.resourceAlertsEnabled, sample.processCount > 0 else {
            if sample.processCount == 0 {
                cpuAlertActive = false
                memoryAlertActive = false
            }
            return
        }

        let alerts = ResourceAlertEvaluator.evaluate(
            cpuPercent: sample.cpuPercent,
            memoryBytes: sample.memoryBytes,
            cpuThreshold: options.cpuAlertThreshold,
            memoryThresholdMB: options.memoryAlertThresholdMB
        )
        let cpuHigh = alerts.contains { if case .cpu = $0 { return true } else { return false } }
        let memoryHigh = alerts.contains { if case .memoryMB = $0 { return true } else { return false } }

        if cpuHigh && !cpuAlertActive {
            notifyResourceAlert(
                key: "cpu",
                title: L10n.t("\(service.name) CPU 占用过高", "\(service.name) High CPU"),
                body: L10n.t(
                    "当前 CPU \(RuntimeFormat.cpu(sample.cpuPercent))，超过阈值 \(Int(options.cpuAlertThreshold))%。",
                    "CPU usage \(RuntimeFormat.cpu(sample.cpuPercent)) exceeded \(Int(options.cpuAlertThreshold))%."
                )
            )
        }
        if memoryHigh && !memoryAlertActive {
            notifyResourceAlert(
                key: "memory",
                title: L10n.t("\(service.name) 内存占用过高", "\(service.name) High Memory"),
                body: L10n.t(
                    "当前内存 \(RuntimeFormat.memory(sample.memoryBytes))，超过阈值 \(Int(options.memoryAlertThresholdMB)) MB。",
                    "Memory usage \(RuntimeFormat.memory(sample.memoryBytes)) exceeded \(Int(options.memoryAlertThresholdMB)) MB."
                )
            )
        }
        cpuAlertActive = cpuHigh
        memoryAlertActive = memoryHigh
    }

    private func notifyResourceAlert(key: String, title: String, body: String) {
        let now = Date()
        if let last = lastAlertAt[key], now.timeIntervalSince(last) < 300 {
            return
        }
        lastAlertAt[key] = now
        SystemNotifier.notify(title: title, body: body)
    }

    private func signalProcessGroup(_ signal: Int32) {
        let process = terminalView.process
        guard let process else { return }
        let processID = process.shellPid
        guard processID > 0 else {
            if signal == SIGTERM {
                terminalView.terminate()
            }
            return
        }

        if kill(-processID, signal) != 0 {
            kill(processID, signal)
        }
    }

    private func scheduleEscalation() {
        escalationTask?.cancel()
        escalationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self, self.isActive else { return }
            self.signalProcessGroup(SIGKILL)
        }
    }

    private func welcomeText() -> String {
        let command = service.command.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\r\n"
            + "\u{001B}[1mmrun · \(service.name)\u{001B}[0m\r\n"
            + "\(L10n.t("目录", "Directory"))  \(service.directory)\r\n"
            + "\(L10n.t("命令", "Command"))  \(command.isEmpty ? "—" : command)\r\n"
            + "\r\n"
            + L10n.t("点击“启动”运行，或勾选该端自动启动。", "Press Start to run, or check the service to auto-start.")
            + "\r\n\r\n"
    }

    // MARK: - Output processing

    private func scheduleOutputFlush() {
        guard outputFlushTask == nil else { return }
        outputFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let self else { return }
            self.outputFlushTask = nil
            self.processOutputSnapshot()
        }
    }

    private func currentPlainText() -> String {
        let data = terminalView.getBufferAsData(kind: .active)
        return ANSIText.strip(data)
    }

    private func processOutputSnapshot() {
        let text = currentPlainText()

        if let conflict = PortConflictDetector.detect(in: text) {
            let signature = "\(conflict.port)|\(conflict.line)"
            if signature != lastConflictSignature {
                lastConflictSignature = signature
                portConflict = conflict
                SystemNotifier.notify(
                    title: L10n.t("\(service.name) 端口冲突", "\(service.name) Port Conflict"),
                    body: L10n.t(
                        "端口 \(conflict.port) 已被占用。",
                        "Port \(conflict.port) is already in use."
                    )
                )
            }
        }

        guard options.loggingEnabled, logFileURL != nil else { return }
        if text.count < lastLoggedLength {
            lastLoggedLength = 0
        }
        if text.count > lastLoggedLength {
            let start = text.index(text.startIndex, offsetBy: lastLoggedLength)
            let delta = String(text[start...])
            appendLog(delta)
            lastLoggedLength = text.count
        }
    }

    private func prepareLogFileIfNeeded() {
        guard options.loggingEnabled else {
            logFileURL = nil
            return
        }
        let logsDirectory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/mrun", isDirectory: true)
        let workspacePart = Self.sanitizeFileName(workspaceName.isEmpty ? "workspace" : workspaceName)
        let servicePart = Self.sanitizeFileName(service.name)
        let url = logsDirectory.appendingPathComponent("\(workspacePart)-\(servicePart).log")
        try? FileManager.default.createDirectory(at: logsDirectory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        logFileURL = url
    }

    private func appendLog(_ text: String) {
        guard options.loggingEnabled, let logFileURL, let data = text.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: logFileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }

    private static func sanitizeFileName(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let name = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return name.isEmpty ? "service" : name
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        escalationTask?.cancel()
        metricsTask?.cancel()
        metricsTask = nil
        pendingRestart = false
        fail("\(L10n.t("启动失败", "Failed to start"))：\(error)")
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        escalationTask?.cancel()
        escalationTask = nil
        metricsTask?.cancel()
        metricsTask = nil
        pid = nil
        startedAt = nil
        metrics = .empty

        if pendingRestart {
            pendingRestart = false
            stopRequested = false
            terminalView.feed(
                text: "\u{001B}[36m[mrun] \(L10n.t("重新启动", "Restarting"))…\u{001B}[0m\r\n"
            )
            startNow()
            return
        }

        if stopRequested {
            stopRequested = false
            status = .idle
            terminalView.feed(text: "\r\n\u{001B}[90m[mrun] \(L10n.t("已停止", "Stopped"))\u{001B}[0m\r\n")
            return
        }

        if let exitCode, exitCode != 0 {
            status = .failed("\(L10n.t("退出码", "Exit code")) \(exitCode)")
            terminalView.feed(
                text: "\r\n\u{001B}[31m[mrun] \(L10n.t("进程退出，退出码", "Process exited with code")) \(exitCode)\u{001B}[0m\r\n"
            )
            if options.notifyOnCrash {
                SystemNotifier.notify(
                    title: L10n.t("\(service.name) 异常退出", "\(service.name) Exited Unexpectedly"),
                    body: L10n.t(
                        "退出码 \(exitCode)。",
                        "Exit code \(exitCode)."
                    )
                )
            }
        } else {
            status = .idle
            terminalView.feed(text: "\r\n\u{001B}[90m[mrun] \(L10n.t("进程已退出", "Process exited"))\u{001B}[0m\r\n")
        }
    }
}

enum TerminalRuntime {
    static func environment() -> [String] {
        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        environment.removeAll { $0.hasPrefix("TERM_PROGRAM=") }
        environment.append("TERM_PROGRAM=mrun")
        environment.append("COLORTERM=truecolor")
        return environment
    }

    static func environment(
        workspaceEnvironment: [EnvironmentEntry],
        serviceEnvironment: [EnvironmentEntry]
    ) -> [String] {
        var base: [String: String] = [:]
        for entry in environment() {
            guard let separator = entry.firstIndex(of: "=") else { continue }
            base[String(entry[..<separator])] = String(entry[entry.index(after: separator)...])
        }
        let merged = EnvironmentResolver.merge(
            base: base,
            workspace: workspaceEnvironment,
            service: serviceEnvironment
        )
        return merged.map { "\($0.key)=\($0.value)" }.sorted()
    }
}
