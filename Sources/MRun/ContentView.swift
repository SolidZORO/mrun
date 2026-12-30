import AppKit
import Combine
import MRunCore
import SwiftUI

private struct EditorRequest: Identifiable {
    let id = UUID()
    let config: AppConfig
    let workspaceID: UUID
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: UpdateController
    @Environment(\.colorScheme) private var colorScheme
    @State private var editorRequest: EditorRequest?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                WorkspaceTabsView(
                    model: model,
                    onAdd: { openEditor(addingWorkspace: true) },
                    onEdit: { workspaceID in openEditor(workspaceID: workspaceID) }
                )
                Divider()
                WorkspaceControlsView(model: model)
                Divider()
            }
            .background(Color(nsColor: .windowBackgroundColor))

            ZStack {
                if model.splitMode == .off {
                    ZStack {
                        TerminalPane(session: model.activeSession)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if model.activeSession == nil {
                            VStack(spacing: 8) {
                                Image(systemName: "terminal")
                                    .font(.system(size: 30, weight: .light))
                                Text("在右上角添加一个项目标签")
                                    .font(.system(size: 13))
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .background(
                        model.activeSession == nil
                            ? Color(nsColor: .windowBackgroundColor)
                            : Color.clear
                    )
                    .padding(5)
                    .background(
                        TerminalSurroundShape(gap: 5)
                            .fill(
                                model.activeSession == nil
                                    ? Color(nsColor: .windowBackgroundColor)
                                    : Color(nsColor: model.config.terminalSurfaceColor),
                                style: FillStyle(eoFill: true)
                            )
                    )
                } else {
                    SplitTerminalView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                UpdateProgressBanner(updates: updates)
                    .padding(.top, 10)
            }
        }
        .frame(minWidth: 920, minHeight: 560)
        .background(WindowTransparencyConfigurator(transparent: model.isWindowTransparent))
        .preferredColorScheme(model.config.terminalTheme == .system ? nil : .dark)
        .task {
            updates.prepareForRelaunch = { [model] in
                model.prepareForUpdateRelaunch()
            }
            updates.disableAutoUpdate = { [model] in
                model.setAutoUpdate(false)
            }
            updates.autoUpdateEnabled = model.config.autoUpdate
            model.resumeAfterUpdateIfNeeded()
            updates.startAutomaticChecks()
        }
        .onChange(of: model.config.autoUpdate) { _, enabled in
            updates.autoUpdateEnabled = enabled
        }
        .onChange(of: colorScheme) { _, _ in
            DispatchQueue.main.async {
                model.reapplySystemTerminalTheme()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mrunNewWorkspace)) { _ in
            guard editorRequest == nil else { return }
            openEditor(addingWorkspace: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .mrunOpenSettings)) { _ in
            guard editorRequest == nil else { return }
            if let workspaceID = model.selectedWorkspaceID {
                openEditor(workspaceID: workspaceID)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mrunCycleSplitMode)) { _ in
            guard editorRequest == nil else { return }
            model.cycleSplitMode()
        }
        .sheet(item: $editorRequest) { request in
            ConfigEditorView(
                config: request.config,
                selectedWorkspaceID: request.workspaceID,
                configPath: model.configPath,
                onSave: { newConfig in
                    model.applyConfig(newConfig)
                }
            )
        }
        .alert(
            "mrun",
            isPresented: Binding(
                get: { model.notice != nil },
                set: { isPresented in
                    if !isPresented {
                        model.notice = nil
                    }
                }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.notice ?? "")
        }
    }

    private func openEditor(addingWorkspace: Bool = false, workspaceID: UUID? = nil) {
        var draft = model.config
        var targetWorkspaceID = workspaceID ?? model.selectedWorkspaceID

        if addingWorkspace {
            let workspace = Workspace(
                name: "新项目",
                services: [
                    Service(
                        name: "Web",
                        directory: "~/Sites/my-site",
                        command: "pnpm dev"
                    ),
                ]
            )
            draft.workspaces.append(workspace)
            targetWorkspaceID = workspace.id
        }

        guard let targetWorkspaceID,
              draft.workspaces.contains(where: { $0.id == targetWorkspaceID }) else {
            return
        }
        editorRequest = EditorRequest(config: draft, workspaceID: targetWorkspaceID)
    }
}

private struct UpdateProgressBanner: View {
    @ObservedObject var updates: UpdateController

    var body: some View {
        Group {
            switch updates.state {
            case .downloading(let manifest, let progress):
                banner(
                    title: "正在下载更新 v\(manifest.normalizedVersion)",
                    progress: progress
                )
            case .installing(let manifest):
                banner(
                    title: "正在安装更新 v\(manifest.normalizedVersion)，即将重启…",
                    progress: nil
                )
            default:
                EmptyView()
            }
        }
        .allowsHitTesting(false)
    }

    private func banner(title: String, progress: Double?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let progress {
                        Text("\(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                if let progress {
                    ProgressView(value: min(max(progress, 0), 1), total: 1)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(width: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }
}

private struct TerminalSurroundShape: Shape {
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        let inner = rect.insetBy(dx: gap, dy: gap)
        if inner.width > 0, inner.height > 0 {
            path.addRect(inner)
        }
        return path
    }
}

private struct WindowTransparencyConfigurator: NSViewRepresentable {
    let transparent: Bool

    func makeNSView(context: Context) -> WindowTransparencyView {
        let view = WindowTransparencyView()
        view.transparent = transparent
        return view
    }

    func updateNSView(_ nsView: WindowTransparencyView, context: Context) {
        nsView.transparent = transparent
    }
}

private final class WindowTransparencyView: NSView {
    var transparent = false {
        didSet {
            guard oldValue != transparent else { return }
            apply()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply()
        DispatchQueue.main.async { [weak self] in
            self?.apply()
        }
    }

    private func apply() {
        guard let window else { return }
        if transparent {
            window.isOpaque = false
            window.backgroundColor = .clear
        } else {
            window.isOpaque = true
            window.backgroundColor = .windowBackgroundColor
        }
    }
}

private enum TabStatusDotMetrics {
    static let verticalOffset: CGFloat = {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let lineHeight = font.ascender - font.descender + font.leading
        let lineCenterFromTop = lineHeight / 2
        let xHeightCenterFromTop = font.ascender + font.leading / 2 - font.xHeight / 2
        return xHeightCenterFromTop - lineCenterFromTop
    }()
}

private struct WorkspaceTabsView: View {
    @ObservedObject var model: AppModel
    let onAdd: () -> Void
    let onEdit: (UUID) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.borderless)
            .help("添加项目标签 (⌘N)")
            .accessibilityLabel("添加项目标签")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(model.config.workspaces) { workspace in
                        workspaceTab(workspace)
                    }
                }
                .padding(.vertical, 1)
            }

            Spacer(minLength: 4)

            Button {
                model.cycleSplitMode()
            } label: {
                Image(systemName: splitSymbolName)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(model.splitMode == .off ? Color.primary : Color.accentColor)
            }
            .buttonStyle(.borderless)
            .help(splitHelpText)
            .accessibilityLabel("分列")

            Button {
                onEdit(model.selectedWorkspaceID ?? model.config.workspaces[0].id)
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.borderless)
            .help("设置 (⌘,)")
            .accessibilityLabel("设置")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var splitSymbolName: String {
        model.splitMode == .vertical ? "rectangle.split.1x2" : "rectangle.split.2x1"
    }

    private var splitHelpText: String {
        switch model.splitMode {
        case .off:
            return "分列：关闭（点击或 ⌘\\ 切换为竖排）"
        case .vertical:
            return "分列：竖排（点击或 ⌘\\ 切换为横排）"
        case .horizontal:
            return "分列：横排（点击或 ⌘\\ 取消）"
        }
    }

    private func workspaceTab(_ workspace: Workspace) -> some View {
        let selected = workspace.id == model.selectedWorkspaceID
        let running = model.runningCount(in: workspace)

        return Button {
            model.selectWorkspace(workspace.id)
        } label: {
            HStack(spacing: 6) {
                if running > 0 {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                        .offset(y: TabStatusDotMetrics.verticalOffset)
                }
                Text(workspace.name)
                    .lineLimit(1)
                if running > 0 {
                    Text("\(running)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(selected ? Color.accentColor.opacity(0.25) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("编辑配置…") {
                onEdit(workspace.id)
            }
            Button("关闭标签", role: .destructive) {
                model.closeWorkspace(workspace.id)
            }
            .disabled(model.config.workspaces.count <= 1)
        }
    }
}

private struct SplitTerminalView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let services = model.selectedWorkspace?.services ?? []
        Group {
            switch model.splitMode {
            case .vertical:
                VStack(spacing: 0) {
                    ForEach(Array(services.enumerated()), id: \.element.id) { index, service in
                        if index > 0 {
                            splitDivider
                        }
                        splitPane(service)
                    }
                }
            case .horizontal:
                HStack(spacing: 0) {
                    ForEach(Array(services.enumerated()), id: \.element.id) { index, service in
                        if index > 0 {
                            splitDivider
                        }
                        splitPane(service)
                    }
                }
            case .off:
                EmptyView()
            }
        }
    }

    private func splitPane(_ service: Service) -> some View {
        SplitTerminalPane(model: model, service: service)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(5)
            .background(
                TerminalSurroundShape(gap: 5)
                    .fill(
                        Color(nsColor: model.config.terminalSurfaceColor),
                        style: FillStyle(eoFill: true)
                    )
            )
            .contentShape(Rectangle())
            .onTapGesture {
                select(service)
            }
    }

    private func select(_ service: Service) {
        guard let workspaceID = model.selectedWorkspaceID else { return }
        model.selectService(service.id, in: workspaceID)
    }

    @ViewBuilder
    private var splitDivider: some View {
        if model.splitMode == .vertical {
            Rectangle()
                .fill(SplitChrome.divider)
                .frame(height: 1)
        } else {
            Rectangle()
                .fill(SplitChrome.divider)
                .frame(width: 1)
        }
    }
}

private enum SplitChrome {
    static var divider: Color {
        solidColor(dark: 0.55, light: 0.52)
    }

    private static func solidColor(dark: CGFloat, light: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let value = isDark ? dark : light
            return NSColor(srgbRed: value, green: value, blue: value, alpha: 1)
        })
    }
}

private struct SplitTerminalPane: View {
    @ObservedObject var model: AppModel
    let service: Service

    var body: some View {
        let session = model.sessions[service.id]
        let selected = service.id == model.selectedServiceID

        VStack(spacing: 0) {
            Button {
                select()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor(session?.status ?? .idle))
                        .frame(width: 6, height: 6)
                    Text(service.name)
                        .font(.caption.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(
                Color(nsColor: .windowBackgroundColor)
                    .overlay(selected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .help("切换到 \(service.name)")

            Rectangle()
                .fill(SplitChrome.divider)
                .frame(height: 1)

            if let session {
                TerminalPane(
                    session: session,
                    autoFocus: selected,
                    onActivate: { select() }
                )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "terminal")
                        .font(.system(size: 22, weight: .light))
                    Text("没有可显示的服务")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
    }

    private func select() {
        guard let workspaceID = model.selectedWorkspaceID else { return }
        model.selectService(service.id, in: workspaceID)
    }
}

private struct WorkspaceControlsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let workspace = model.selectedWorkspace {
            HStack(spacing: 8) {
                actionButtons(workspace: workspace)

                Divider()
                    .frame(height: 16)

                serviceControls(workspace: workspace)
                    .layoutPriority(1)

                Spacer(minLength: 4)

                if let serviceID = model.selectedServiceID,
                   let service = workspace.services.first(where: { $0.id == serviceID }) {
                    statusSummary(session: model.sessions[serviceID])
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)

                    directoryLabel(service.directory)
                        .layoutPriority(0)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    private func serviceControls(workspace: Workspace) -> some View {
        let controls = HStack(spacing: 4) {
            ForEach(workspace.services) { service in
                serviceControl(service, in: workspace)
            }
        }
        .padding(.vertical, 1)
        .fixedSize(horizontal: true, vertical: false)

        return ViewThatFits(in: .horizontal) {
            controls

            ScrollView(.horizontal, showsIndicators: false) {
                controls
            }
            .frame(width: 300, alignment: .leading)
        }
    }

    private func actionButtons(workspace: Workspace) -> some View {
        HStack(spacing: 5) {
            HeaderActionButton(
                icon: "play.fill",
                title: "启动",
                help: "启动当前标签中勾选的服务",
                disabled: !workspace.services.contains(where: \.enabled)
            ) {
                model.startSelectedWorkspace()
            }

            HeaderActionButton(
                icon: "arrow.clockwise",
                title: "重启",
                help: "重启当前标签中勾选的服务",
                disabled: !workspace.services.contains(where: \.enabled)
            ) {
                model.restartSelectedWorkspace()
            }

            HeaderActionButton(
                icon: "stop.fill",
                title: "停止",
                help: "停止当前标签中的全部服务",
                disabled: !model.hasActiveServices(in: workspace)
            ) {
                model.stopSelectedWorkspace()
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func serviceControl(_ service: Service, in workspace: Workspace) -> some View {
        let selected = service.id == model.selectedServiceID
        let session = model.sessions[service.id]

        return HStack(spacing: 4) {
            Toggle(
                "",
                isOn: Binding(
                    get: {
                        model.config.workspaces
                            .first(where: { $0.id == workspace.id })?
                            .services
                            .first(where: { $0.id == service.id })?
                            .enabled ?? false
                    },
                    set: { enabled in
                        model.setEnabled(enabled, workspaceID: workspace.id, serviceID: service.id)
                    }
                )
            )
            .labelsHidden()
            .toggleStyle(.checkbox)
            .controlSize(.small)

            Button {
                model.selectService(service.id, in: workspace.id)
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor(session?.status ?? .idle))
                        .frame(width: 7, height: 7)
                    Text(service.name)
                        .lineLimit(1)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(selected ? Color.primary.opacity(0.08) : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .help(service.command)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func statusSummary(session: TerminalSession?) -> some View {
        HStack(spacing: 8) {
            if let session {
                Circle()
                    .fill(statusColor(session.status))
                    .frame(width: 6, height: 6)

                Text(statusText(session.status))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(session.status.label)

                if let pid = session.pid {
                    Text(verbatim: "PID \(String(pid))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                if session.isActive || session.pid != nil {
                    RuntimeMetricsInline(session: session)
                }
            }
        }
    }

    private func directoryLabel(_ path: String) -> some View {
        Button {
            let directory = NSString(string: path).expandingTildeInPath
            NSWorkspace.shared.open(URL(fileURLWithPath: directory, isDirectory: true))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "folder")
                    .font(.system(size: 10, weight: .medium))
                Text(abbreviatedHomePath(path))
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("在 Finder 中打开 \(path)")
        .frame(minWidth: 60, alignment: .trailing)
    }
}

private struct HeaderActionButton: View {
    let icon: String
    let title: String
    let help: String
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 14, height: 14)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(title)
    }
}

private struct RuntimeMetricsInline: View {
    @ObservedObject var session: TerminalSession

    var body: some View {
        HStack(spacing: 9) {
            if let startedAt = session.startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    MetricItem(
                        icon: "clock",
                        text: RuntimeFormat.duration(from: startedAt, to: context.date)
                    )
                }
            }

            if session.metrics.processCount > 0 {
                MetricItem(
                    icon: "square.stack.3d.up",
                    text: "\(session.metrics.processCount) 进程"
                )
                .help("\(session.metrics.processCount) 个进程")
                MetricItem(
                    icon: "cpu",
                    text: "CPU \(RuntimeFormat.cpu(session.metrics.cpuPercent))"
                )
                MetricItem(
                    icon: "memorychip",
                    text: RuntimeFormat.memory(session.metrics.memoryBytes)
                )
                if !session.metrics.listeningPorts.isEmpty {
                    PortLinksView(ports: session.metrics.listeningPorts)
                }
            } else if session.isActive {
                MetricItem(icon: "hourglass", text: "采样中…")
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
}

private struct PortLinksView: View {
    let ports: [Int]
    @State private var hoveredPort: Int?

    private var visiblePorts: [Int] {
        Array(ports.prefix(3))
    }

    var body: some View {
        HStack(spacing: 4) {
            if let first = visiblePorts.first {
                Button {
                    open(first)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "network")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                        Text("端口")
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text(verbatim: "打开 http://localhost:\(first)"))
            }

            ForEach(Array(visiblePorts.enumerated()), id: \.element) { index, port in
                if index > 0 {
                    Text(",")
                        .foregroundStyle(.tertiary)
                }
                Button {
                    open(port)
                } label: {
                    Text(String(port))
                        .underline(hoveredPort == port)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering {
                        hoveredPort = port
                    } else if hoveredPort == port {
                        hoveredPort = nil
                    }
                }
                .help(Text(verbatim: "打开 http://localhost:\(port)"))
            }

            if ports.count > visiblePorts.count {
                Text("+\(ports.count - visiblePorts.count)")
                    .foregroundStyle(.tertiary)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func open(_ port: Int) {
        guard let url = RuntimeFormat.localhostURL(for: port) else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct MetricItem: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(text)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

private func statusColor(_ status: SessionStatus) -> Color {
    switch status {
    case .idle:
        return Color.secondary.opacity(0.45)
    case .running:
        return .green
    case .stopping:
        return .orange
    case .failed:
        return .red
    }
}

private func statusText(_ status: SessionStatus) -> String {
    switch status {
    case .failed(let message):
        if message.count > 24 {
            return "\(message.prefix(22))…"
        }
        return message
    default:
        return status.label
    }
}

private func abbreviatedHomePath(_ path: String) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    if path == home {
        return "~"
    }
    if path.hasPrefix(home + "/") {
        return "~" + path.dropFirst(home.count)
    }
    return path
}
