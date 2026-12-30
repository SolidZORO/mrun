import AppKit
import MRunCore
import SwiftTerm
import SwiftUI
import UniformTypeIdentifiers

private enum SettingsSection: Hashable {
    case appearance
    case updates
    case workspace(UUID)
}

private enum SettingsField: Hashable {
    case workspaceName
}

struct ConfigEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: SettingsField?

    @State private var draft: AppConfig
    @State private var selectedWorkspaceID: UUID
    @State private var selectedSection: SettingsSection

    let configPath: String
    let onSave: (AppConfig) -> Void

    init(
        config: AppConfig,
        selectedWorkspaceID: UUID,
        configPath: String,
        onSave: @escaping (AppConfig) -> Void
    ) {
        _draft = State(initialValue: config)
        let validWorkspaceID = config.workspaces.contains(where: { $0.id == selectedWorkspaceID })
            ? selectedWorkspaceID
            : (config.workspaces.first?.id ?? UUID())
        _selectedWorkspaceID = State(initialValue: validWorkspaceID)
        _selectedSection = State(initialValue: .workspace(validWorkspaceID))
        self.configPath = configPath
        self.onSave = onSave
    }

    private var selectedWorkspaceIndex: Int? {
        guard case .workspace(let workspaceID) = selectedSection else { return nil }
        return draft.workspaces.firstIndex { $0.id == workspaceID }
    }

    private var isWorkspaceSelected: Bool {
        if case .workspace = selectedSection {
            return true
        }
        return false
    }

    private var validationMessage: String? {
        if draft.workspaces.isEmpty {
            return "至少需要一个标签。"
        }
        for workspace in draft.workspaces {
            if workspace.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "标签名称不能为空。"
            }
            if workspace.services.isEmpty {
                return "标签“\(workspace.name)”至少需要一个服务。"
            }
            for service in workspace.services {
                if service.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return "服务名称不能为空。"
                }
                if service.directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return "服务“\(service.name)”的目录不能为空。"
                }
                if service.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return "服务“\(service.name)”的命令不能为空。"
                }
            }
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            HStack(spacing: 0) {
                sidebar
                Divider()
                detailContent
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footer
        }
        .frame(width: 820, height: 610)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            guard isWorkspaceSelected else { return }
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled, isWorkspaceSelected else { return }
            focusedField = .workspaceName
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("设置")
                    .font(.system(size: 17, weight: .semibold))
                Text("配置文件：\(configPath)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            Text("保存后立即生效")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("通用")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            appearanceRow
            updatesRow

            Divider()
                .padding(.vertical, 2)

            HStack {
                Text("标签")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    addWorkspace()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("添加标签")
            }

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(draft.workspaces) { workspace in
                        workspaceRow(workspace)
                    }
                }
            }

            Button(role: .destructive) {
                removeSelectedWorkspace()
            } label: {
                Label("删除标签", systemImage: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(!isWorkspaceSelected || draft.workspaces.count <= 1)
        }
        .padding(14)
        .frame(width: 185, alignment: .topLeading)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.45))
    }

    private var appearanceRow: some View {
        let selected = selectedSection == .appearance
        return Button {
            selectedSection = .appearance
        } label: {
            HStack(spacing: 7) {
                Image(systemName: selected ? "paintpalette.fill" : "paintpalette")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                Text("终端外观")
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    private var updatesRow: some View {
        let selected = selectedSection == .updates
        return Button {
            selectedSection = .updates
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                Text("软件更新")
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    private func workspaceRow(_ workspace: Workspace) -> some View {
        let selected = selectedSection == .workspace(workspace.id)
        return Button {
            selectedSection = .workspace(workspace.id)
            selectedWorkspaceID = workspace.id
        } label: {
            HStack(spacing: 7) {
                Image(systemName: selected ? "folder.fill" : "folder")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                Text(workspace.name)
                    .lineLimit(1)
                Spacer()
                Text("\(workspace.services.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .appearance:
            AppearanceEditor(draft: $draft)
        case .updates:
            UpdateSettingsEditor(draft: $draft)
        case .workspace:
            if let index = selectedWorkspaceIndex {
                WorkspaceEditor(
                    workspace: $draft.workspaces[index],
                    nameFocus: $focusedField
                )
            } else {
                ContentUnavailableView("没有标签", systemImage: "sidebar.left")
            }
        }
    }

    private var footer: some View {
        HStack {
            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                Text("路径支持 ~；目录、命令变更后对应服务会重新创建。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("取消") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button("保存") {
                save()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(validationMessage != nil)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func addWorkspace() {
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
        selectedWorkspaceID = workspace.id
        selectedSection = .workspace(workspace.id)
    }

    private func removeSelectedWorkspace() {
        guard case .workspace(let workspaceID) = selectedSection,
              draft.workspaces.count > 1 else {
            return
        }
        draft.workspaces.removeAll { $0.id == workspaceID }
        if let first = draft.workspaces.first {
            selectedWorkspaceID = first.id
            selectedSection = .workspace(first.id)
        }
    }

    private func save() {
        var cleaned = draft
        for workspaceIndex in cleaned.workspaces.indices {
            cleaned.workspaces[workspaceIndex].name = cleaned.workspaces[workspaceIndex].name
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for serviceIndex in cleaned.workspaces[workspaceIndex].services.indices {
                cleaned.workspaces[workspaceIndex].services[serviceIndex].name =
                    cleaned.workspaces[workspaceIndex].services[serviceIndex].name
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                cleaned.workspaces[workspaceIndex].services[serviceIndex].directory =
                    cleaned.workspaces[workspaceIndex].services[serviceIndex].directory
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                cleaned.workspaces[workspaceIndex].services[serviceIndex].command =
                    cleaned.workspaces[workspaceIndex].services[serviceIndex].command
                        .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        cleaned.terminalFontSize = cleaned.effectiveTerminalFontSize
        cleaned.selectedWorkspaceID = selectedWorkspaceID
        cleaned.normalizeSelections()
        onSave(cleaned)
        dismiss()
    }
}

private struct UpdateSettingsEditor: View {
    @Binding var draft: AppConfig

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("软件更新")
                        .font(.system(size: 16, weight: .semibold))
                    Text("mrun 会从 GitHub Releases 获取新版本。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $draft.autoUpdate) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("自动更新")
                            .font(.system(size: 13, weight: .medium))
                        Text("启动时检查新版本，发现后提示下载安装；下载过程会显示进度，安装完成后自动重启并恢复运行中的服务。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )

                Text("关闭后不再自动检查新版本，仍可在「关于 mrun」里手动检查更新。在更新提示里点击「不再提醒」也会自动关闭这个开关。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct AppearanceEditor: View {
    @Binding var draft: AppConfig

    private var fontSizes: ClosedRange<Int> {
        AppConfig.minimumTerminalFontSize...AppConfig.maximumTerminalFontSize
    }

    private var effectiveFontSize: Int {
        draft.effectiveTerminalFontSize
    }

    private var fontSizeBinding: Binding<Double> {
        Binding(
            get: { Double(effectiveFontSize) },
            set: { newValue in
                draft.terminalFontSize = min(
                    max(Int(newValue.rounded()), fontSizes.lowerBound),
                    fontSizes.upperBound
                )
            }
        )
    }

    private var fontSizeStepperBinding: Binding<Int> {
        Binding(
            get: { effectiveFontSize },
            set: { newValue in
                draft.terminalFontSize = min(
                    max(newValue, fontSizes.lowerBound),
                    fontSizes.upperBound
                )
            }
        )
    }

    private var themeDefaultOpacity: Double {
        draft.themeDefaultTerminalOpacity
    }

    private var effectiveOpacity: Double {
        draft.effectiveTerminalOpacity
    }

    private var opacityBinding: Binding<Double> {
        Binding(
            get: { effectiveOpacity },
            set: { newValue in
                draft.terminalBackgroundOpacity = min(
                    max(newValue, AppConfig.minimumTerminalOpacity),
                    1
                )
            }
        )
    }

    private var opacityHint: String {
        let defaultPercent = Int((themeDefaultOpacity * 100).rounded())
        if defaultPercent < 100 {
            return "调低后可以透出后面的窗口。当前主题默认不透明度是 \(defaultPercent)%。"
        }
        return "调低后可以透出后面的窗口。当前主题默认不透明（100%）。"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("终端外观")
                        .font(.system(size: 16, weight: .semibold))
                    Text("主题和透明背景会应用到所有标签页的终端。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("配色主题")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        ForEach(TerminalTheme.allCases, id: \.self) { theme in
                            themeCard(theme)
                        }
                    }

                    sourceDescription
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("背景不透明度")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((effectiveOpacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Slider(value: opacityBinding, in: AppConfig.minimumTerminalOpacity...1)
                        if let configured = draft.terminalBackgroundOpacity,
                           abs(configured - themeDefaultOpacity) > 0.005 {
                            Button("恢复主题默认") {
                                draft.terminalBackgroundOpacity = nil
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                    }

                    Text(opacityHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("字体大小")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(effectiveFontSize) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Slider(
                            value: fontSizeBinding,
                            in: Double(fontSizes.lowerBound)...Double(fontSizes.upperBound),
                            step: 1
                        )
                        Stepper("", value: fontSizeStepperBinding, in: fontSizes)
                            .labelsHidden()
                        if effectiveFontSize != AppConfig.defaultTerminalFontSize {
                            Button("恢复默认") {
                                draft.terminalFontSize = AppConfig.defaultTerminalFontSize
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                    }

                    Text("范围 \(fontSizes.lowerBound)–\(fontSizes.upperBound) pt，默认 \(AppConfig.defaultTerminalFontSize) pt。仅影响终端内容。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ThemePreview(
                    model: draft.terminalTheme.previewModel,
                    opacity: effectiveOpacity,
                    fontSize: effectiveFontSize
                )
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func themeCard(_ theme: TerminalTheme) -> some View {
        let selected = draft.terminalTheme == theme
        let model = theme.previewModel
        let background = Color(nsColor: model.background)
        let foreground = Color(nsColor: model.foreground)

        return Button {
            draft.terminalTheme = theme
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(theme.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.45))
                }

                HStack(spacing: 7) {
                    Text("Aa")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(foreground)
                        .frame(width: 34, height: 26)
                        .background(background)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(theme.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 3) {
                            ForEach(Array(model.ansi.prefix(8).enumerated()), id: \.offset) { _, color in
                                Circle()
                                    .fill(color.swiftUIColor)
                                    .frame(width: 6, height: 6)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(
                        selected
                            ? Color.accentColor.opacity(0.12)
                            : Color(nsColor: .controlBackgroundColor).opacity(0.65)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(
                        selected ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.08),
                        lineWidth: selected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("主题 \(theme.displayName)")
    }

    private var sourceDescription: some View {
        Group {
            if let resolved = draft.terminalTheme.resolvedPalette {
                HStack(spacing: 5) {
                    Image(systemName: resolved.sourceURL == nil ? "paintbrush" : "doc.text")
                    if let sourceURL = resolved.sourceURL {
                        Text("读取自 \(sourceURL.lastPathComponent)")
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(sourceURL.deletingLastPathComponent().path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.tertiary)
                    } else if draft.terminalTheme == .monokai {
                        Text("内置 Monokai 配色（未找到 Monokai.terminal，使用等价内置值）")
                    } else {
                        Text("内置 Matrix 配色")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(resolved.sourceURL?.path ?? draft.terminalTheme.displayName)
            } else {
                Text("跟随 macOS 当前的浅色 / 深色外观。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ThemePreview: View {
    let model: TerminalThemePreviewModel
    let opacity: Double
    let fontSize: Int

    private var previewFontSize: CGFloat {
        min(
            max(CGFloat(fontSize), CGFloat(AppConfig.minimumTerminalFontSize)),
            CGFloat(AppConfig.maximumTerminalFontSize)
        )
    }

    private var colors: [SwiftUI.Color] {
        model.ansi.prefix(16).map(\.swiftUIColor)
    }

    var body: some View {
        ZStack {
            CheckerboardBackground()
            Color(nsColor: model.background)
                .opacity(opacity)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(colors[2])
                        .frame(width: 6, height: 6)
                    Text("mrun · API")
                        .font(.system(size: previewFontSize, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(nsColor: model.foreground))
                }

                HStack(spacing: 6) {
                    Text("$")
                        .foregroundStyle(colors[2])
                    Text("pnpm dev")
                        .foregroundStyle(Color(nsColor: model.foreground))
                    Text("ready")
                        .foregroundStyle(colors[3])
                    Text("http://localhost:3000")
                        .foregroundStyle(colors[6])
                }
                .font(.system(size: previewFontSize, design: .monospaced))
                .lineLimit(1)

                HStack(spacing: 3) {
                    ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color)
                            .frame(height: 8)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 92)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

private struct CheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 9
            let columns = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            for row in 0..<rows {
                for column in 0..<columns {
                    let rect = CGRect(
                        x: CGFloat(column) * cell,
                        y: CGFloat(row) * cell,
                        width: cell,
                        height: cell
                    )
                    let color = (row + column).isMultiple(of: 2)
                        ? Color.white.opacity(0.18)
                        : Color.black.opacity(0.16)
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

private struct WorkspaceEditor: View {
    @Binding var workspace: Workspace
    let nameFocus: FocusState<SettingsField?>.Binding
    @State private var draggingServiceID: UUID?
    @State private var dropTargetServiceID: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("标签名称")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("例如 My Project", text: $workspace.name)
                        .textFieldStyle(.roundedBorder)
                        .focused(nameFocus, equals: .workspaceName)
                }

                HStack {
                    Text("服务")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("拖拽排序")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button {
                        workspace.services.append(
                            Service(
                                name: "新服务",
                                directory: workspace.services.last?.directory ?? "~/Sites",
                                command: "pnpm dev"
                            )
                        )
                    } label: {
                        Label("添加服务", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                }

                ForEach($workspace.services) { $service in
                    ServiceEditor(
                        service: $service,
                        isDropTarget: dropTargetServiceID == service.id,
                        onDragStarted: { draggingServiceID = service.id }
                    ) {
                        workspace.services.removeAll { $0.id == service.id }
                    }
                    .onDrop(
                        of: [UTType.text],
                        delegate: ServiceDropDelegate(
                            targetServiceID: service.id,
                            services: $workspace.services,
                            draggingServiceID: $draggingServiceID,
                            dropTargetServiceID: $dropTargetServiceID
                        )
                    )
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ServiceEditor: View {
    @Binding var service: Service
    let isDropTarget: Bool
    let onDragStarted: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isDropTarget ? Color.accentColor : Color.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
                    .help("拖拽调整顺序")
                    .onDrag {
                        onDragStarted()
                        return NSItemProvider(object: service.id.uuidString as NSString)
                    }
                Toggle("启用", isOn: $service.enabled)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                TextField("名称", text: $service.name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("删除服务")
            }

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("目录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 7) {
                        TextField("~/Sites/project", text: $service.directory)
                            .textFieldStyle(.roundedBorder)
                        Button("选择…") {
                            chooseDirectory()
                        }
                    }
                }
                GridRow {
                    Text("命令")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("pnpm dev", text: $service.command)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(
                    isDropTarget ? Color.accentColor : Color.primary.opacity(0.08),
                    lineWidth: isDropTarget ? 1.5 : 1
                )
        )
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择项目目录"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            service.directory = url.path
        }
    }
}

private struct ServiceDropDelegate: DropDelegate {
    let targetServiceID: UUID
    @Binding var services: [Service]
    @Binding var draggingServiceID: UUID?
    @Binding var dropTargetServiceID: UUID?

    func validateDrop(info: DropInfo) -> Bool {
        draggingServiceID != nil
    }

    func dropEntered(info: DropInfo) {
        guard draggingServiceID != nil else { return }
        dropTargetServiceID = targetServiceID
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetServiceID == targetServiceID {
            dropTargetServiceID = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggingServiceID = nil
            dropTargetServiceID = nil
        }
        guard let draggingServiceID,
              draggingServiceID != targetServiceID,
              let sourceIndex = services.firstIndex(where: { $0.id == draggingServiceID }),
              let targetIndex = services.firstIndex(where: { $0.id == targetServiceID }) else {
            return false
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            let service = services.remove(at: sourceIndex)
            services.insert(service, at: targetIndex)
        }
        return true
    }
}
