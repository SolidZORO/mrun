import AppKit
import Combine
import MRunCore
import SwiftUI

private struct EditorRequest: Identifiable {
    let id = UUID()
    let config: AppConfig
    let workspaceID: UUID
    let startAddingWorkspace: Bool
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: UpdateController
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @State private var editorRequest: EditorRequest?
    @State private var currentWorkspaceID: UUID?
    @State private var isSearchVisible = false

    let pinnedWorkspaceID: UUID?

    init(pinnedWorkspaceID: UUID? = nil) {
        self.pinnedWorkspaceID = pinnedWorkspaceID
        _currentWorkspaceID = State(initialValue: pinnedWorkspaceID)
    }

    private var activeWorkspaceID: UUID? {
        if let currentWorkspaceID,
           model.config.workspaces.contains(where: { $0.id == currentWorkspaceID }) {
            return currentWorkspaceID
        }
        return model.selectedWorkspaceID ?? model.config.workspaces.first?.id
    }

    private var activeWorkspace: Workspace? {
        guard let activeWorkspaceID else { return nil }
        return model.workspace(activeWorkspaceID)
    }

    private var activeSession: TerminalSession? {
        guard let activeWorkspaceID else { return nil }
        return model.session(in: activeWorkspaceID)
    }

    var body: some View {
        alertContent
    }

    private var framedContent: some View {
        mainContent
        .frame(minWidth: 920, minHeight: 560)
        .background(WindowTransparencyConfigurator(transparent: model.isWindowTransparent))
        .preferredColorScheme(model.config.terminalTheme == .system ? nil : .dark)
    }

    private var taskContent: some View {
        framedContent
        .task {
            updates.prepareForRelaunch = { [model] in
                model.prepareForUpdateRelaunch()
            }
            updates.disableAutoUpdate = { [model] in
                model.setAutoUpdate(false)
            }
            updates.autoUpdateEnabled = model.config.autoUpdate
            model.performLaunchTasks()
            updates.startAutomaticChecks()
        }
        .onAppear {
            if currentWorkspaceID == nil {
                currentWorkspaceID = activeWorkspaceID
            }
        }
    }

    private var changeContent: some View {
        taskContent
        .onChange(of: model.config.selectedWorkspaceID) { _, newValue in
            guard pinnedWorkspaceID == nil else { return }
            if let newValue {
                currentWorkspaceID = newValue
            }
        }
        .onChange(of: model.config.autoUpdate) { _, enabled in
            updates.autoUpdateEnabled = enabled
        }
        .onChange(of: model.searchRequestID) { _, _ in
            isSearchVisible = true
        }
        .onChange(of: colorScheme) { _, _ in
            DispatchQueue.main.async {
                model.reapplySystemTerminalTheme()
            }
        }
    }

    private var notificationContent: some View {
        changeContent
        .onReceive(NotificationCenter.default.publisher(for: .mrunNewWorkspace)) { _ in
            guard editorRequest == nil else { return }
            openEditor(addingWorkspace: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .mrunOpenSettings)) { _ in
            guard editorRequest == nil else { return }
            if let workspaceID = activeWorkspaceID {
                openEditor(workspaceID: workspaceID)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mrunCycleSplitMode)) { _ in
            guard editorRequest == nil else { return }
            model.cycleSplitMode()
        }
        .onReceive(NotificationCenter.default.publisher(for: .mrunSearchTerminal)) { _ in
            isSearchVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .mrunOpenWorkspaceWindow)) { notification in
            if let workspaceID = notification.object as? UUID {
                openWindow(id: "workspace", value: workspaceID)
            }
        }
    }

    private var sheetContent: some View {
        notificationContent
        .sheet(item: $editorRequest) { request in
            ConfigEditorView(
                config: request.config,
                selectedWorkspaceID: request.workspaceID,
                configPath: model.configPath,
                startAddingWorkspace: request.startAddingWorkspace,
                onSave: { newConfig in
                    model.applyConfig(newConfig)
                    if pinnedWorkspaceID == nil,
                       let selected = newConfig.selectedWorkspaceID {
                        currentWorkspaceID = selected
                    }
                }
            )
            .environmentObject(updates)
        }
    }

    private var alertContent: some View {
        sheetContent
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
            Button(L10n.t("好", "OK"), role: .cancel) {}
        } message: {
            Text(model.notice ?? "")
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            headerArea
            terminalArea
        }
    }

    private var headerArea: some View {
        VStack(spacing: 0) {
            WorkspaceTabsView(
                model: model,
                selectedWorkspaceID: activeWorkspaceID,
                onSelect: { workspaceID in
                    currentWorkspaceID = workspaceID
                    if pinnedWorkspaceID == nil {
                        model.selectWorkspace(workspaceID)
                    }
                },
                onAdd: { openEditor(addingWorkspace: true) },
                onEdit: { workspaceID in openEditor(workspaceID: workspaceID) }
            )
            Divider()
            if let activeWorkspaceID {
                WorkspaceControlsView(model: model, workspaceID: activeWorkspaceID)
                Divider()
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var terminalArea: some View {
        ZStack {
            terminalBody
            if isSearchVisible, let activeSession {
                VStack {
                    HStack {
                        Spacer()
                        TerminalSearchBar(
                            session: activeSession,
                            isPresented: $isSearchVisible
                        )
                    }
                    Spacer()
                }
                .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            UpdateProgressBanner(updates: updates)
                .padding(.top, 10)
        }
    }

    @ViewBuilder
    private var terminalBody: some View {
        if model.splitMode == .off {
            defaultTerminalPane
        } else if let activeWorkspaceID {
            SplitTerminalView(model: model, workspaceID: activeWorkspaceID)
        }
    }

    private var defaultTerminalPane: some View {
        ZStack {
            TerminalPane(session: activeSession)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if activeSession == nil {
                VStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.system(size: 30, weight: .light))
                    Text(L10n.t("在右上角添加一个项目标签", "Add a workspace tab to get started"))
                        .font(.system(size: 13))
                }
                .foregroundStyle(.secondary)
            }
        }
        .background(
            activeSession == nil
                ? Color(nsColor: .windowBackgroundColor)
                : Color.clear
        )
        .padding(5)
        .background(
            TerminalSurroundShape(gap: 5)
                .fill(
                    activeSession == nil
                        ? Color(nsColor: .windowBackgroundColor)
                        : Color(nsColor: model.config.terminalSurfaceColor),
                    style: FillStyle(eoFill: true)
                )
        )
    }

    private func openEditor(addingWorkspace: Bool = false, workspaceID: UUID? = nil) {
        var draft = model.config
        var targetWorkspaceID = workspaceID ?? activeWorkspaceID

        if addingWorkspace {
            let workspace = Workspace(
                name: L10n.t("新项目", "New Project"),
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
        editorRequest = EditorRequest(
            config: draft,
            workspaceID: targetWorkspaceID,
            startAddingWorkspace: addingWorkspace
        )
    }
}

private struct UpdateProgressBanner: View {
    @ObservedObject var updates: UpdateController

    var body: some View {
        Group {
            switch updates.state {
            case .downloading(let manifest, let progress):
                banner(
                    title: L10n.t(
                        "正在下载更新 v\(manifest.normalizedVersion)",
                        "Downloading update v\(manifest.normalizedVersion)"
                    ),
                    progress: progress,
                    actions: [
                        BannerAction(title: L10n.t("取消", "Cancel"), style: .secondary) {
                            updates.cancelDownload()
                        },
                    ]
                )
            case .paused(let manifest, let progress):
                banner(
                    title: L10n.t(
                        "下载已暂停 v\(manifest.normalizedVersion)",
                        "Download paused v\(manifest.normalizedVersion)"
                    ),
                    progress: progress,
                    actions: [
                        BannerAction(title: L10n.t("继续", "Resume"), style: .primary) {
                            updates.retryDownload()
                        },
                        BannerAction(title: L10n.t("放弃", "Discard"), style: .secondary) {
                            updates.discardPendingDownload()
                        },
                    ]
                )
            case .downloadFailed(let manifest, let message):
                banner(
                    title: L10n.t(
                        "下载 v\(manifest.normalizedVersion) 失败：\(message)",
                        "Download v\(manifest.normalizedVersion) failed: \(message)"
                    ),
                    progress: nil,
                    actions: [
                        BannerAction(title: L10n.t("重试", "Retry"), style: .primary) {
                            updates.retryDownload()
                        },
                        BannerAction(title: L10n.t("放弃", "Discard"), style: .secondary) {
                            updates.discardPendingDownload()
                        },
                    ]
                )
            case .installing(let manifest):
                banner(
                    title: L10n.t(
                        "正在安装更新 v\(manifest.normalizedVersion)，即将重启…",
                        "Installing v\(manifest.normalizedVersion), restarting soon…"
                    ),
                    progress: nil,
                    actions: []
                )
            default:
                EmptyView()
            }
        }
    }

    private struct BannerAction: Identifiable {
        let id = UUID()
        let title: String
        let style: Style
        let action: () -> Void

        enum Style {
            case primary
            case secondary
        }
    }

    private func banner(title: String, progress: Double?, actions: [BannerAction]) -> some View {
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

            if !actions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(actions) { item in
                        Button(item.title, action: item.action)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(item.style == .primary ? Color.accentColor : nil)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(width: actions.isEmpty ? 360 : 470)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
    }
}

private struct TerminalSearchBar: View {
    @ObservedObject var session: TerminalSession
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var caseSensitive = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(L10n.t("查找…", "Find…"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .frame(width: 150)
                .focused($focused)
                .onSubmit {
                    session.findNextMatch()
                }
            if !query.isEmpty {
                Text("\(session.searchMatchTotal == 0 ? 0 : session.searchMatchIndex + 1)/\(session.searchMatchTotal)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 32)
            }
            Button {
                session.findPreviousMatch()
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(query.isEmpty)
            Button {
                session.findNextMatch()
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .disabled(query.isEmpty)
            Button {
                caseSensitive.toggle()
                session.search(query, caseSensitive: caseSensitive)
            } label: {
                Text("Aa")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(caseSensitive ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(L10n.t("区分大小写", "Case sensitive"))
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .help(L10n.t("关闭查找 (Esc)", "Close Find (Esc)"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .onAppear {
            DispatchQueue.main.async {
                focused = true
            }
        }
        .onChange(of: query) { _, newValue in
            session.search(newValue, caseSensitive: caseSensitive)
        }
        .onExitCommand {
            close()
        }
    }

    private func close() {
        session.clearSearch()
        isPresented = false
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
    let selectedWorkspaceID: UUID?
    let onSelect: (UUID) -> Void
    let onAdd: () -> Void
    let onEdit: (UUID) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.borderless)
            .help(L10n.t("添加项目标签 (⌘N)", "Add Workspace Tab (⌘N)"))
            .accessibilityLabel(L10n.t("添加项目标签", "Add Workspace Tab"))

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
            .accessibilityLabel(L10n.t("分列", "Split View"))

            Button {
                onEdit(selectedWorkspaceID ?? model.config.workspaces[0].id)
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.borderless)
            .help(L10n.t("设置 (⌘,)", "Settings (⌘,)"))
            .accessibilityLabel(L10n.t("设置", "Settings"))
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
            return L10n.t("分列：关闭（点击或 ⌘\\ 切换为竖排）", "Split: off (click or ⌘\\ for vertical)")
        case .vertical:
            return L10n.t("分列：竖排（点击或 ⌘\\ 切换为横排）", "Split: vertical (click or ⌘\\ for horizontal)")
        case .horizontal:
            return L10n.t("分列：横排（点击或 ⌘\\ 取消）", "Split: horizontal (click or ⌘\\ to turn off)")
        }
    }

    private func workspaceTab(_ workspace: Workspace) -> some View {
        let selected = workspace.id == selectedWorkspaceID
        let running = model.runningCount(in: workspace)

        return Button {
            onSelect(workspace.id)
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
            Button(L10n.t("编辑配置…", "Edit Configuration…")) {
                onEdit(workspace.id)
            }
            Button(L10n.t("复制项目", "Duplicate Workspace")) {
                model.duplicateWorkspace(workspace.id)
            }
            Button(L10n.t("在新窗口打开", "Open in New Window")) {
                NotificationCenter.default.post(
                    name: .mrunOpenWorkspaceWindow,
                    object: workspace.id
                )
            }
            Divider()
            Button(L10n.t("关闭标签", "Close Tab"), role: .destructive) {
                model.closeWorkspace(workspace.id)
            }
            .disabled(model.config.workspaces.count <= 1)
        }
    }
}

private struct SplitTerminalView: View {
    @ObservedObject var model: AppModel
    let workspaceID: UUID

    var body: some View {
        let services = model.workspace(workspaceID)?.services ?? []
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
        SplitTerminalPane(model: model, workspaceID: workspaceID, service: service)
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
                model.selectService(service.id, in: workspaceID)
            }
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
    let workspaceID: UUID
    let service: Service

    var body: some View {
        let session = model.sessions[service.id]
        let selected = service.id == model.selectedServiceID(in: workspaceID)

        VStack(spacing: 0) {
            Button {
                model.selectService(service.id, in: workspaceID)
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
            .help(L10n.t("切换到 \(service.name)", "Switch to \(service.name)"))

            Rectangle()
                .fill(SplitChrome.divider)
                .frame(height: 1)

            if let session {
                TerminalPane(
                    session: session,
                    autoFocus: selected,
                    onActivate: {
                        model.selectService(service.id, in: workspaceID)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "terminal")
                        .font(.system(size: 22, weight: .light))
                    Text(L10n.t("没有可显示的服务", "No service to display"))
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
    }
}

private struct WorkspaceControlsView: View {
    @ObservedObject var model: AppModel
    let workspaceID: UUID

    private var workspace: Workspace? {
        model.workspace(workspaceID)
    }

    var body: some View {
        if let workspace {
            HStack(spacing: 8) {
                actionButtons(workspace: workspace)

                Divider()
                    .frame(height: 16)

                serviceControls(workspace: workspace)
                    .layoutPriority(1)

                Spacer(minLength: 4)

                if let serviceID = model.selectedServiceID(in: workspaceID),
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
                title: L10n.t("启动", "Start"),
                help: L10n.t("启动当前标签中勾选的服务", "Start enabled services in this workspace"),
                disabled: !workspace.services.contains(where: \.enabled)
            ) {
                model.startWorkspace(workspace.id)
            }

            HeaderActionButton(
                icon: "arrow.clockwise",
                title: L10n.t("重启", "Restart"),
                help: L10n.t("重启当前标签中勾选的服务", "Restart enabled services in this workspace"),
                disabled: !workspace.services.contains(where: \.enabled)
            ) {
                model.restartWorkspace(workspace.id)
            }

            HeaderActionButton(
                icon: "stop.fill",
                title: L10n.t("停止", "Stop"),
                help: L10n.t("停止当前标签中的全部服务", "Stop all services in this workspace"),
                disabled: !model.hasActiveServices(in: workspace)
            ) {
                model.stopWorkspace(workspace.id)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func serviceControl(_ service: Service, in workspace: Workspace) -> some View {
        let selected = service.id == model.selectedServiceID(in: workspace.id)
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

                if let conflict = session.portConflict {
                    PortConflictBadge(conflict: conflict)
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
        .help(L10n.t("在 Finder 中打开 \(path)", "Reveal \(path) in Finder"))
        .frame(minWidth: 60, alignment: .trailing)
    }
}

private struct PortConflictBadge: View {
    let conflict: PortConflictDetector.Conflict

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(L10n.t("端口 \(conflict.port) 被占用", "Port \(conflict.port) in use"))
                .font(.caption)
                .foregroundStyle(.orange)
                .lineLimit(1)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.orange.opacity(0.14))
        )
        .help(conflict.line)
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
    @State private var showProcesses = false
    @State private var showResources = false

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
                Button {
                    showProcesses = true
                } label: {
                    MetricItem(
                        icon: "square.stack.3d.up",
                        text: "\(session.metrics.processCount) \(L10n.t("进程", "procs"))"
                    )
                }
                .buttonStyle(.plain)
                .help(L10n.t("查看进程树", "View process tree"))
                .popover(isPresented: $showProcesses, arrowEdge: .bottom) {
                    ProcessTreeView(session: session)
                }

                Button {
                    showResources = true
                } label: {
                    MetricItem(
                        icon: "cpu",
                        text: "CPU \(RuntimeFormat.cpu(session.metrics.cpuPercent))",
                        highlighted: session.cpuAlertActive || session.memoryAlertActive
                    )
                }
                .buttonStyle(.plain)
                .help(L10n.t("查看资源占用曲线", "View resource usage"))
                .popover(isPresented: $showResources, arrowEdge: .bottom) {
                    ResourceHistoryView(session: session)
                }

                MetricItem(
                    icon: "memorychip",
                    text: RuntimeFormat.memory(session.metrics.memoryBytes),
                    highlighted: session.memoryAlertActive
                )

                if !session.metrics.listeningPorts.isEmpty {
                    PortLinksView(ports: session.metrics.listeningPorts)
                }
            } else if session.isActive {
                MetricItem(icon: "hourglass", text: L10n.t("采样中…", "Sampling…"))
            }

            if let logFileURL = session.logFileURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([logFileURL])
                } label: {
                    Image(systemName: "doc.text")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("打开日志文件：\(logFileURL.path)", "Show log file: \(logFileURL.path)"))
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
}

private struct ProcessTreeView: View {
    @ObservedObject var session: TerminalSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("进程树", "Process Tree"))
                .font(.system(size: 12, weight: .semibold))
            if session.metrics.processes.isEmpty {
                Text(L10n.t("正在采样…", "Sampling…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(session.metrics.processes.enumerated()), id: \.element.id) { _, process in
                            HStack(spacing: 6) {
                                Text(String(repeating: "  ", count: depth(of: process)))
                                    .font(.system(size: 10, design: .monospaced))
                                Image(systemName: process.pid == session.pid ? "circle.fill" : "arrow.turn.down.right")
                                    .font(.system(size: 7))
                                    .foregroundStyle(.tertiary)
                                Text(verbatim: "\(process.pid)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(commandName(process.command))
                                    .font(.system(size: 10, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help(process.command)
                                Spacer(minLength: 6)
                                Text("CPU \(RuntimeFormat.cpu(process.cpuPercent))")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(RuntimeFormat.memory(process.memoryBytes))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(12)
        .frame(width: 460, alignment: .leading)
    }

    private func depth(of process: SessionProcess) -> Int {
        let byPID = Dictionary(uniqueKeysWithValues: session.metrics.processes.map { ($0.pid, $0) })
        var depth = 0
        var current = process
        while let parent = byPID[current.parentPID], parent.pid != current.pid, depth < 12 {
            depth += 1
            current = parent
        }
        return depth
    }

    private func commandName(_ command: String) -> String {
        let parts = command.split(separator: " ")
        guard let first = parts.first else { return command }
        let base = URL(fileURLWithPath: String(first)).lastPathComponent
        if parts.count > 1 {
            return base + " " + parts.dropFirst().joined(separator: " ")
        }
        return base
    }
}

private struct ResourceHistoryView: View {
    @ObservedObject var session: TerminalSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("资源占用", "Resource Usage"))
                .font(.system(size: 12, weight: .semibold))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("CPU")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text(RuntimeFormat.cpu(session.metrics.cpuPercent))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                SparklineView(
                    values: session.resourceHistory.map(\.cpuPercent),
                    color: session.cpuAlertActive ? .orange : .green,
                    threshold: session.cpuAlertActive ? nil : nil
                )
                .frame(height: 46)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.t("内存", "Memory"))
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text(RuntimeFormat.memory(session.metrics.memoryBytes))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                SparklineView(
                    values: session.resourceHistory.map { Double($0.memoryBytes) / (1024 * 1024) },
                    color: session.memoryAlertActive ? .orange : .blue,
                    threshold: nil
                )
                .frame(height: 46)
            }

            Text(
                session.resourceHistory.isEmpty
                    ? L10n.t("等待采样数据…", "Waiting for samples…")
                    : L10n.t(
                        "最近 \(session.resourceHistory.count) 个采样点，每 2 秒一次。",
                        "Last \(session.resourceHistory.count) samples, every 2 seconds."
                    )
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 280)
    }
}

private struct SparklineView: View {
    let values: [Double]
    let color: Color
    let threshold: Double?

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let maxValue = max(values.max() ?? 1, 1)
            let stepX = values.count > 1 ? size.width / CGFloat(values.count - 1) : 0
            var path = Path()
            for (index, value) in values.enumerated() {
                let x = CGFloat(index) * stepX
                let normalized = CGFloat(value / maxValue)
                let y = size.height - normalized * size.height
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(path, with: .color(color), lineWidth: 1.5)

            var fill = path
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            context.fill(fill, with: .color(color.opacity(0.12)))
        }
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.primary.opacity(0.04))
        )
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
                        Text(L10n.t("端口", "Port"))
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text(verbatim: "http://localhost:\(first)"))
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
                .help(Text(verbatim: "http://localhost:\(port)"))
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
    var highlighted: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(highlighted ? Color.orange : Color.secondary.opacity(0.7))
            Text(text)
                .lineLimit(1)
                .foregroundStyle(highlighted ? Color.orange : Color.secondary)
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
