import AppKit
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
            return "未运行"
        case .running:
            return "运行中"
        case .stopping:
            return "正在停止"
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

@MainActor
final class TerminalSession: NSObject, ObservableObject, LocalProcessTerminalViewDelegate {
    @Published private(set) var status: SessionStatus = .idle
    @Published private(set) var pid: pid_t?
    @Published private(set) var startedAt: Date?
    @Published private(set) var metrics: SessionMetrics = .empty

    private(set) var service: Service
    let terminalView: LocalProcessTerminalView

    private var pendingRestart = false
    private var stopRequested = false
    private var escalationTask: Task<Void, Never>?
    private var metricsTask: Task<Void, Never>?
    private var theme: TerminalTheme
    private var backgroundOpacity: Double?
    private var fontSize: Int

    var isActive: Bool {
        status.isActive
    }

    init(
        service: Service,
        theme: TerminalTheme,
        backgroundOpacity: Double? = nil,
        fontSize: Int = AppConfig.defaultTerminalFontSize
    ) {
        self.service = service
        self.theme = theme
        self.backgroundOpacity = backgroundOpacity
        self.fontSize = min(
            max(fontSize, AppConfig.minimumTerminalFontSize),
            AppConfig.maximumTerminalFontSize
        )
        self.terminalView = LocalProcessTerminalView(frame: .zero)
        super.init()

        terminalView.processDelegate = self
        terminalView.font = NSFont.monospacedSystemFont(
            ofSize: CGFloat(self.fontSize),
            weight: .regular
        )
        applyTheme(theme, backgroundOpacity: backgroundOpacity)
        terminalView.feed(text: welcomeText())
        TerminalRegistry.shared.register(self)
    }

    func update(service: Service) {
        let wasEnabled = self.service.enabled
        self.service = service
        if wasEnabled && !service.enabled {
            stop()
        }
    }

    func applyFontSize(_ size: Int) {
        let clamped = min(
            max(size, AppConfig.minimumTerminalFontSize),
            AppConfig.maximumTerminalFontSize
        )
        fontSize = clamped
        terminalView.font = NSFont.monospacedSystemFont(
            ofSize: CGFloat(clamped),
            weight: .regular
        )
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
        terminalView.feed(text: "\r\n\u{001B}[33m[mrun] 正在重启 \(service.name)…\u{001B}[0m\r\n")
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
        terminalView.feed(text: "\r\n\u{001B}[33m[mrun] 正在停止 \(service.name)…\u{001B}[0m\r\n")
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
        pendingRestart = false
        stopRequested = true
        guard isActive else { return }

        status = .stopping
        signalProcessGroup(SIGTERM)
        usleep(180_000)
        signalProcessGroup(SIGKILL)
    }

    private func startNow() {
        escalationTask?.cancel()
        escalationTask = nil
        pendingRestart = false
        stopRequested = false
        metricsTask?.cancel()
        metricsTask = nil
        pid = nil
        metrics = .empty

        let directory = NSString(string: service.directory).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            fail("目录不存在：\(directory)")
            return
        }

        let command = service.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            fail("命令为空")
            return
        }

        terminalView.feed(
            text: "\r\n\u{001B}[36m[mrun] ▶ \(command)\u{001B}[0m\r\n"
        )
        status = .running
        startedAt = Date()

        let script = "setopt no_monitor\n\(command)"
        terminalView.startProcess(
            executable: "/bin/zsh",
            args: ["-ilc", script],
            environment: TerminalRuntime.environment(),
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
                self.metrics = sample
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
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
        "\r\n"
            + "\u{001B}[1mmrun · \(service.name)\u{001B}[0m\r\n"
            + "目录  \(service.directory)\r\n"
            + "命令  \(service.command)\r\n"
            + "\r\n"
            + "点击“启动”运行，或勾选该端自动启动。\r\n"
            + "\r\n"
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        escalationTask?.cancel()
        metricsTask?.cancel()
        metricsTask = nil
        pendingRestart = false
        fail("启动失败：\(error)")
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
            terminalView.feed(text: "\u{001B}[36m[mrun] 重新启动…\u{001B}[0m\r\n")
            startNow()
            return
        }

        if stopRequested {
            stopRequested = false
            status = .idle
            terminalView.feed(text: "\r\n\u{001B}[90m[mrun] 已停止\u{001B}[0m\r\n")
            return
        }

        if let exitCode, exitCode != 0 {
            status = .failed("退出码 \(exitCode)")
            terminalView.feed(
                text: "\r\n\u{001B}[31m[mrun] 进程退出，退出码 \(exitCode)\u{001B}[0m\r\n"
            )
        } else {
            status = .idle
            terminalView.feed(text: "\r\n\u{001B}[90m[mrun] 进程已退出\u{001B}[0m\r\n")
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
}
