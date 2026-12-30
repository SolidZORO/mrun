import AppKit
import MRunCore
import SwiftTerm
import SwiftUI
import UniformTypeIdentifiers

private enum SettingsSection: Hashable {
    case general
    case shortcuts
    case appearance
    case updates
    case workspace(UUID)
}

private enum SettingsField: Hashable {
    case workspaceName
}

struct ConfigEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var updates: UpdateController
    @FocusState private var focusedField: SettingsField?

    @State private var draft: AppConfig
    @State private var selectedWorkspaceID: UUID
    @State private var selectedSection: SettingsSection
    @State private var draggingWorkspaceID: UUID?
    @State private var dropTargetWorkspaceID: UUID?
    @State private var notice: String?

    let configPath: String
    let onSave: (AppConfig) -> Void
    private let focusWorkspaceOnAppear: Bool

    init(
        config: AppConfig,
        selectedWorkspaceID: UUID,
        configPath: String,
        startAddingWorkspace: Bool = false,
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
        self.focusWorkspaceOnAppear = startAddingWorkspace
            || config.workspaces.contains(where: { $0.id == selectedWorkspaceID })
    }

    private var selectedWorkspaceIndex: Int? {
        draft.workspaces.firstIndex { $0.id == selectedWorkspaceID }
    }

    private var isWorkspaceSelected: Bool {
        if case .workspace = selectedSection {
            return true
        }
        return false
    }

    private var validationMessage: String? {
        if draft.workspaces.isEmpty {
            return L10n.t("至少需要一个标签。", "At least one workspace is required.")
        }
        for workspace in draft.workspaces {
            if workspace.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t("标签名称不能为空。", "Workspace name cannot be empty.")
            }
            if workspace.services.isEmpty {
                return L10n.t(
                    "标签“\(workspace.name)”至少需要一个服务。",
                    "Workspace \"\(workspace.name)\" needs at least one service."
                )
            }
            if let invalidKey = firstInvalidEnvironmentKey(in: workspace.environment) {
                return L10n.t(
                    "项目“\(workspace.name)”的环境变量名“\(invalidKey)”无效。",
                    "Invalid environment variable \"\(invalidKey)\" in workspace \"\(workspace.name)\"."
                )
            }
            let fallbackCommand = workspace.defaultCommand
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for service in workspace.services {
                if service.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return L10n.t("服务名称不能为空。", "Service name cannot be empty.")
                }
                if service.directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return L10n.t(
                        "服务“\(service.name)”的目录不能为空。",
                        "Directory for service \"\(service.name)\" cannot be empty."
                    )
                }
                let command = service.command.trimmingCharacters(in: .whitespacesAndNewlines)
                if command.isEmpty && fallbackCommand.isEmpty {
                    return L10n.t(
                        "服务“\(service.name)”的命令不能为空。",
                        "Command for service \"\(service.name)\" cannot be empty."
                    )
                }
                if let invalidKey = firstInvalidEnvironmentKey(in: service.environment) {
                    return L10n.t(
                        "服务“\(service.name)”的环境变量名“\(invalidKey)”无效。",
                        "Invalid environment variable \"\(invalidKey)\" in service \"\(service.name)\"."
                    )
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
        .frame(width: 880, height: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            guard focusWorkspaceOnAppear, isWorkspaceSelected else { return }
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled, isWorkspaceSelected else { return }
            focusedField = .workspaceName
        }
        .alert(
            "mrun",
            isPresented: Binding(
                get: { notice != nil },
                set: { isPresented in
                    if !isPresented { notice = nil }
                }
            )
        ) {
            Button(L10n.t("好", "OK"), role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("设置", "Settings"))
                    .font(.system(size: 17, weight: .semibold))
                Text(L10n.t("配置文件：\(configPath)", "Config file: \(configPath)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            Text(L10n.t("保存后立即生效", "Changes apply on save"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("设置", "Settings"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            generalRow
            shortcutsRow
            appearanceRow
            updatesRow

            Divider()
                .padding(.vertical, 2)

            HStack {
                Text(L10n.t("标签", "Workspaces"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    addWorkspace()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help(L10n.t("添加标签", "Add workspace"))
            }

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(draft.workspaces) { workspace in
                        workspaceRow(workspace)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    duplicateSelectedWorkspace()
                } label: {
                    Image(systemName: "plus.square.on.square")
                }
                .buttonStyle(.borderless)
                .disabled(selectedWorkspaceIndex == nil)
                .help(L10n.t("复制当前项目", "Duplicate workspace"))

                Button(role: .destructive) {
                    removeSelectedWorkspace()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .disabled(!isWorkspaceSelected || draft.workspaces.count <= 1)
                .help(L10n.t("删除当前项目", "Delete workspace"))

                Spacer()

                Button {
                    importConfig()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .buttonStyle(.borderless)
                .help(L10n.t("导入配置…", "Import Config…"))

                Button {
                    exportConfig()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.borderless)
                .help(L10n.t("导出配置…", "Export Config…"))
            }
        }
        .padding(14)
        .frame(width: 190, alignment: .topLeading)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.45))
    }

    private var generalRow: some View {
        sidebarRow(
            title: L10n.t("通用", "General"),
            icon: selectedSection == .general ? "gearshape.fill" : "gearshape",
            selected: selectedSection == .general
        ) {
            selectedSection = .general
        }
    }

    private var shortcutsRow: some View {
        sidebarRow(
            title: L10n.t("快捷键", "Shortcuts"),
            icon: "keyboard",
            selected: selectedSection == .shortcuts
        ) {
            selectedSection = .shortcuts
        }
    }

    private var appearanceRow: some View {
        sidebarRow(
            title: L10n.t("终端外观", "Terminal"),
            icon: selectedSection == .appearance ? "paintpalette.fill" : "paintpalette",
            selected: selectedSection == .appearance
        ) {
            selectedSection = .appearance
        }
    }

    private var updatesRow: some View {
        sidebarRow(
            title: L10n.t("软件更新", "Updates"),
            icon: "arrow.triangle.2.circlepath",
            selected: selectedSection == .updates
        ) {
            selectedSection = .updates
        }
    }

    private func sidebarRow(
        title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 16)
                Text(title)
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
        let isDropTarget = dropTargetWorkspaceID == workspace.id
        return Button {
            selectedSection = .workspace(workspace.id)
            selectedWorkspaceID = workspace.id
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Image(systemName: selected ? "folder.fill" : "folder")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                Text(workspace.name)
                    .lineLimit(1)
                Spacer()
                Text("\(workspace.services.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        selected
                            ? Color.accentColor.opacity(0.14)
                            : (isDropTarget ? Color.accentColor.opacity(0.08) : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .onDrag {
            draggingWorkspaceID = workspace.id
            return NSItemProvider(object: workspace.id.uuidString as NSString)
        }
        .onDrop(
            of: [UTType.text],
            delegate: WorkspaceDropDelegate(
                targetWorkspaceID: workspace.id,
                workspaces: $draft.workspaces,
                draggingWorkspaceID: $draggingWorkspaceID,
                dropTargetWorkspaceID: $dropTargetWorkspaceID
            )
        )
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .general:
            GeneralEditor(draft: $draft)
        case .shortcuts:
            ShortcutsEditor(draft: $draft)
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
                ContentUnavailableView(
                    L10n.t("没有标签", "No Workspace"),
                    systemImage: "sidebar.left"
                )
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
                Text(
                    L10n.t(
                        "路径支持 ~；目录、命令或环境变量变更后对应服务会重新创建。",
                        "Paths support ~; changing directory, command, or environment recreates the service."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L10n.t("取消", "Cancel")) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button(L10n.t("保存", "Save")) {
                save()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(validationMessage != nil)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func firstInvalidEnvironmentKey(in entries: [EnvironmentEntry]) -> String? {
        for entry in entries where entry.enabled {
            let key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if key.isEmpty && value.isEmpty { continue }
            if !EnvironmentResolver.isValidKey(key) {
                return key.isEmpty ? L10n.t("(空)", "(empty)") : key
            }
        }
        return nil
    }

    private func addWorkspace() {
        let workspace = Workspace(
            name: L10n.t("新项目", "New Project"),
            defaultCommand: "pnpm dev",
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

    private func duplicateSelectedWorkspace() {
        guard let index = selectedWorkspaceIndex else { return }
        let copy = draft.workspaces[index].duplicate(nameSuffix: L10n.t("副本", "Copy"))
        draft.workspaces.append(copy)
        selectedWorkspaceID = copy.id
        selectedSection = .workspace(copy.id)
    }

    private func removeSelectedWorkspace() {
        guard draft.workspaces.count > 1,
              let index = selectedWorkspaceIndex else {
            return
        }
        draft.workspaces.remove(at: index)
        if let first = draft.workspaces.first {
            selectedWorkspaceID = first.id
            selectedSection = .workspace(first.id)
        }
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("导入 mrun 配置", "Import mrun Config")
        panel.prompt = L10n.t("导入", "Import")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let imported = try JSONDecoder().decode(AppConfig.self, from: data)
            draft = imported
            if let first = imported.workspaces.first {
                selectedWorkspaceID = first.id
                selectedSection = .workspace(first.id)
            }
            notice = L10n.t("已导入配置，点击保存后生效。", "Config imported. Save to apply.")
        } catch {
            notice = L10n.t(
                "导入失败：\(error.localizedDescription)",
                "Import failed: \(error.localizedDescription)"
            )
        }
    }

    private func exportConfig() {
        let panel = NSSavePanel()
        panel.title = L10n.t("导出 mrun 配置", "Export mrun Config")
        panel.nameFieldStringValue = "mrun-config.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(draft)
            try data.write(to: url, options: .atomic)
            notice = L10n.t("配置已导出。", "Config exported.")
        } catch {
            notice = L10n.t(
                "导出失败：\(error.localizedDescription)",
                "Export failed: \(error.localizedDescription)"
            )
        }
    }

    private func cleanedEnvironment(_ entries: [EnvironmentEntry]) -> [EnvironmentEntry] {
        entries.compactMap { entry in
            var next = entry
            next.key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines)
            next.value = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if next.key.isEmpty && next.value.isEmpty { return nil }
            return next
        }
    }

    private func save() {
        var cleaned = draft
        for workspaceIndex in cleaned.workspaces.indices {
            cleaned.workspaces[workspaceIndex].name = cleaned.workspaces[workspaceIndex].name
                .trimmingCharacters(in: .whitespacesAndNewlines)
            cleaned.workspaces[workspaceIndex].defaultCommand = cleaned.workspaces[workspaceIndex].defaultCommand
                .trimmingCharacters(in: .whitespacesAndNewlines)
            cleaned.workspaces[workspaceIndex].environment = cleanedEnvironment(
                cleaned.workspaces[workspaceIndex].environment
            )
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
                cleaned.workspaces[workspaceIndex].services[serviceIndex].environment = cleanedEnvironment(
                    cleaned.workspaces[workspaceIndex].services[serviceIndex].environment
                )
            }
        }
        if let family = cleaned.terminalFontFamily {
            let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
            cleaned.terminalFontFamily = trimmed.isEmpty ? nil : trimmed
        }
        cleaned.terminalFontSize = cleaned.effectiveTerminalFontSize
        cleaned.terminalLineHeight = cleaned.effectiveTerminalLineHeight
        cleaned.terminalLetterSpacing = cleaned.effectiveTerminalLetterSpacing
        cleaned.cpuAlertThreshold = cleaned.effectiveCPUAlertThreshold
        cleaned.memoryAlertThresholdMB = cleaned.effectiveMemoryAlertThresholdMB
        cleaned.selectedWorkspaceID = selectedWorkspaceID
        cleaned.normalizeSelections()
        onSave(cleaned)
        dismiss()
    }
}

private struct WorkspaceDropDelegate: DropDelegate {
    let targetWorkspaceID: UUID
    @Binding var workspaces: [Workspace]
    @Binding var draggingWorkspaceID: UUID?
    @Binding var dropTargetWorkspaceID: UUID?

    func validateDrop(info: DropInfo) -> Bool {
        draggingWorkspaceID != nil
    }

    func dropEntered(info: DropInfo) {
        guard draggingWorkspaceID != nil else { return }
        dropTargetWorkspaceID = targetWorkspaceID
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetWorkspaceID == targetWorkspaceID {
            dropTargetWorkspaceID = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggingWorkspaceID = nil
            dropTargetWorkspaceID = nil
        }
        guard let draggingWorkspaceID,
              draggingWorkspaceID != targetWorkspaceID,
              let sourceIndex = workspaces.firstIndex(where: { $0.id == draggingWorkspaceID }),
              let targetIndex = workspaces.firstIndex(where: { $0.id == targetWorkspaceID }) else {
            return false
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            let workspace = workspaces.remove(at: sourceIndex)
            workspaces.insert(workspace, at: targetIndex)
        }
        return true
    }
}

private struct EditorHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private extension View {
    func settingsCard() -> some View {
        self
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
    }
}

private struct GeneralEditor: View {
    @Binding var draft: AppConfig

    private var cpuBinding: Binding<Double> {
        Binding(
            get: { draft.effectiveCPUAlertThreshold },
            set: { newValue in
                draft.cpuAlertThreshold = min(
                    max(newValue, AppConfig.minimumCPUAlertThreshold),
                    AppConfig.maximumCPUAlertThreshold
                )
            }
        )
    }

    private var memoryBinding: Binding<Double> {
        Binding(
            get: { draft.effectiveMemoryAlertThresholdMB },
            set: { newValue in
                draft.memoryAlertThresholdMB = min(
                    max(newValue, AppConfig.minimumMemoryAlertThresholdMB),
                    AppConfig.maximumMemoryAlertThresholdMB
                )
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EditorHeader(
                    title: L10n.t("通用", "General"),
                    subtitle: L10n.t(
                        "界面语言、启动行为、通知和资源告警。",
                        "Language, launch behavior, notifications, and resource alerts."
                    )
                )

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L10n.t("界面语言", "Language"))
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Picker("", selection: $draft.language) {
                            ForEach(AppLanguage.allCases, id: \.self) { language in
                                Text(language.displayName).tag(language)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                    }

                    Divider()

                    toggleRow(
                        L10n.t("启动时自动运行", "Auto Start on Launch"),
                        caption: L10n.t(
                            "打开 mrun 时自动启动上次正在运行或已勾选的服务。",
                            "Start enabled services automatically when mrun opens."
                        ),
                        isOn: $draft.autoStartOnLaunch
                    )

                    toggleRow(
                        L10n.t("菜单栏常驻", "Show in Menu Bar"),
                        caption: L10n.t(
                            "在菜单栏显示 mrun 图标，可快速启停各个项目。",
                            "Keep an mrun icon in the menu bar for quick workspace controls."
                        ),
                        isOn: $draft.showMenuBarIcon
                    )

                    toggleRow(
                        L10n.t("端口出现后自动打开浏览器", "Open Browser When Port Appears"),
                        caption: L10n.t(
                            "服务开始监听端口时自动打开 http://localhost:端口。",
                            "Open http://localhost:port when a service starts listening."
                        ),
                        isOn: $draft.autoOpenBrowserOnPort
                    )

                    toggleRow(
                        L10n.t("异常退出通知", "Notify on Unexpected Exit"),
                        caption: L10n.t(
                            "服务意外退出时发送系统通知。",
                            "Send a system notification when a service exits unexpectedly."
                        ),
                        isOn: $draft.notifyOnCrash
                    )

                    toggleRow(
                        L10n.t("资源占用告警", "Resource Alerts"),
                        caption: L10n.t(
                            "CPU 或内存超过阈值时发送通知并在状态栏提示。",
                            "Notify and show a badge when CPU or memory exceeds thresholds."
                        ),
                        isOn: $draft.resourceAlertsEnabled
                    )
                }
                .settingsCard()

                if draft.resourceAlertsEnabled {
                    resourceThresholds
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var resourceThresholds: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("告警阈值", "Alert Thresholds"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("CPU 使用率", "CPU Usage"))
                        .font(.system(size: 13))
                    Spacer()
                    Text("\(Int(draft.effectiveCPUAlertThreshold.rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: cpuBinding,
                    in: AppConfig.minimumCPUAlertThreshold...AppConfig.maximumCPUAlertThreshold,
                    step: 5
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("内存占用", "Memory Usage"))
                        .font(.system(size: 13))
                    Spacer()
                    Text("\(Int(draft.effectiveMemoryAlertThresholdMB.rounded())) MB")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: memoryBinding,
                    in: AppConfig.minimumMemoryAlertThresholdMB...16384,
                    step: 128
                )
            }
        }
        .settingsCard()
    }

    private func toggleRow(_ title: String, caption: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
    }
}

private struct ShortcutsEditor: View {
    @Binding var draft: AppConfig
    @State private var recordingAction: ShortcutAction?

    private var categories: [(title: String, actions: [ShortcutAction])] {
        var order: [String] = []
        var groups: [String: [ShortcutAction]] = [:]
        for action in ShortcutAction.allCases {
            let title = L10n.t(action.category.zh, action.category.en)
            if groups[title] == nil {
                order.append(title)
                groups[title] = []
            }
            groups[title]?.append(action)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    private var recordingBinding: Binding<Bool> {
        Binding(
            get: { recordingAction != nil },
            set: { isPresented in
                if !isPresented { recordingAction = nil }
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EditorHeader(
                    title: L10n.t("快捷键", "Shortcuts"),
                    subtitle: L10n.t(
                        "点击快捷键即可重新录制；菜单栏会同步显示。",
                        "Click a shortcut to record a new one. Menus stay in sync."
                    )
                )

                if !draft.shortcuts.conflicts.isEmpty {
                    conflictBanner
                }

                ForEach(categories, id: \.title) { category in
                    shortcutGroup(category.title, actions: category.actions)
                }

                HStack {
                    Button(L10n.t("恢复全部默认快捷键", "Reset All Shortcuts")) {
                        draft.shortcuts.resetAll()
                    }
                    .disabled(draft.shortcutOverrides.isEmpty)
                    Spacer()
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: recordingBinding) {
            if let action = recordingAction {
                ShortcutRecorderSheet(
                    action: action,
                    current: draft.shortcuts.shortcut(for: action),
                    onCapture: { shortcut in
                        var bindings = draft.shortcuts
                        bindings.set(shortcut, for: action)
                        draft.shortcuts = bindings
                        recordingAction = nil
                    },
                    onCancel: {
                        recordingAction = nil
                    }
                )
            }
        }
    }

    private var conflictBanner: some View {
        let conflicts = draft.shortcuts.conflicts
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(L10n.t("存在快捷键冲突", "Shortcut Conflicts"))
                    .font(.system(size: 12, weight: .semibold))
            }
            ForEach(conflicts, id: \.shortcut) { conflict in
                Text(
                    "\(conflict.shortcut.displayString) · "
                        + conflict.actions.map(actionTitle).joined(separator: " / ")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private func shortcutGroup(_ title: String, actions: [ShortcutAction]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                    shortcutRow(action)
                    if index < actions.count - 1 {
                        Divider()
                    }
                }
            }
            .settingsCard()
        }
    }

    private func shortcutRow(_ action: ShortcutAction) -> some View {
        let bindings = draft.shortcuts
        let shortcut = bindings.shortcut(for: action)
        let conflicts = bindings.conflicts(for: action)
        return HStack(spacing: 8) {
            Text(actionTitle(action))
                .font(.system(size: 13))
            Spacer()
            if !conflicts.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(
                        L10n.t("与以下操作冲突：", "Conflicts with: ")
                            + conflicts.map(actionTitle).joined(separator: ", ")
                    )
            }
            Button(shortcut.displayString) {
                recordingAction = action
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .frame(minWidth: 86)
            Button {
                var updated = draft.shortcuts
                updated.reset(action)
                draft.shortcuts = updated
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.borderless)
            .disabled(!bindings.isCustomized(action))
            .help(L10n.t("恢复默认", "Reset to default"))
        }
        .padding(.vertical, 7)
    }

    private func actionTitle(_ action: ShortcutAction) -> String {
        L10n.t(action.title.zh, action.title.en)
    }
}

private struct ShortcutRecorderSheet: View {
    let action: ShortcutAction
    let current: KeyShortcut
    let onCapture: (KeyShortcut) -> Void
    let onCancel: () -> Void
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 14) {
            Text(L10n.t("录制快捷键", "Record Shortcut"))
                .font(.system(size: 15, weight: .semibold))
            Text(L10n.t(action.title.zh, action.title.en))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            ShortcutRecorderView { event in
                handle(event)
            }
            .frame(width: 320, height: 78)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor.opacity(0.6), lineWidth: 1)
            )
            Text(L10n.t("按下新的快捷键 · Esc 取消", "Press a new shortcut · Esc to cancel"))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            HStack {
                Spacer()
                Button(L10n.t("取消", "Cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func handle(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == 53 && modifiers.isEmpty {
            onCancel()
            return
        }
        guard let shortcut = ShortcutRecorderView.shortcut(from: event) else {
            errorMessage = L10n.t(
                "请按下一个按键，或使用 ⌘ / ⌥ / ⌃ 组合键。",
                "Press a key, or use a ⌘ / ⌥ / ⌃ combination."
            )
            return
        }
        guard shortcut.isValid else {
            errorMessage = L10n.t(
                "快捷键需要包含 ⌘、⌥、⌃ 或使用功能键。",
                "Shortcut needs ⌘, ⌥, ⌃, or a function key."
            )
            return
        }
        errorMessage = nil
        onCapture(shortcut)
    }
}

private struct ShortcutRecorderView: NSViewRepresentable {
    let onEvent: (NSEvent) -> Void

    func makeNSView(context: Context) -> RecorderNSView {
        let view = RecorderNSView()
        view.onEvent = onEvent
        return view
    }

    func updateNSView(_ nsView: RecorderNSView, context: Context) {
        nsView.onEvent = onEvent
    }

    static func shortcut(from event: NSEvent) -> KeyShortcut? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        var modifiers: Set<ShortcutModifier> = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }

        if let special = KeyShortcutEvent.specialKey(forKeyCode: event.keyCode) {
            return KeyShortcut(key: special, modifiers: modifiers)
        }
        guard let raw = event.charactersIgnoringModifiers?.lowercased(),
              let first = raw.first else {
            return nil
        }
        return KeyShortcut(key: normalizeCharacter(first), modifiers: modifiers)
    }

    private static func normalizeCharacter(_ character: Character) -> String {
        switch character {
        case "{": return "["
        case "}": return "]"
        case "|": return "\\"
        case "\"": return "'"
        case "<": return ","
        case ">": return "."
        case "?": return "/"
        case ":": return ";"
        case "+": return "="
        case "_": return "-"
        case "~": return "`"
        default: return String(character)
        }
    }
}

private final class RecorderNSView: NSView {
    var onEvent: ((NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        onEvent?(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown {
            onEvent?(event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }
}

@MainActor
private enum FontCatalog {
    static let monospacedFamilies: [String] = {
        NSFontManager.shared.availableFontFamilies.filter { family in
            if let font = NSFont(name: family, size: 12) {
                return font.isFixedPitch
            }
            if let members = NSFontManager.shared.availableMembers(ofFontFamily: family),
               let name = members.first?.first as? String,
               let font = NSFont(name: name, size: 12) {
                return font.isFixedPitch
            }
            return false
        }
        .sorted()
    }()
}

private struct AppearanceEditor: View {
    @Binding var draft: AppConfig
    @State private var showCustomEditor = false
    @State private var notice: String?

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

    private var fontFamilyBinding: Binding<String> {
        Binding(
            get: { draft.terminalFontFamily ?? "" },
            set: { newValue in
                draft.terminalFontFamily = newValue.isEmpty ? nil : newValue
            }
        )
    }

    private var lineHeightBinding: Binding<Double> {
        Binding(
            get: { draft.effectiveTerminalLineHeight },
            set: { newValue in
                draft.terminalLineHeight = min(
                    max(newValue, AppConfig.minimumTerminalLineHeight),
                    AppConfig.maximumTerminalLineHeight
                )
            }
        )
    }

    private var letterSpacingBinding: Binding<Double> {
        Binding(
            get: { draft.effectiveTerminalLetterSpacing },
            set: { newValue in
                draft.terminalLetterSpacing = min(
                    max(newValue, AppConfig.minimumTerminalLetterSpacing),
                    AppConfig.maximumTerminalLetterSpacing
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
            return L10n.t(
                "调低后可以透出后面的窗口。当前主题默认不透明度是 \(defaultPercent)%。",
                "Lower values reveal windows behind mrun. Current theme default opacity is \(defaultPercent)%."
            )
        }
        return L10n.t(
            "调低后可以透出后面的窗口。当前主题默认不透明（100%）。",
            "Lower values reveal windows behind mrun. Current theme default is opaque (100%)."
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EditorHeader(
                    title: L10n.t("终端外观", "Terminal Appearance"),
                    subtitle: L10n.t(
                        "主题、透明背景和字体会应用到所有标签页的终端。",
                        "Theme, transparency, and fonts apply to every terminal."
                    )
                )

                themeSection
                opacitySection
                fontSection
                terminalOptionsSection

                ThemePreview(
                    model: previewModel,
                    opacity: effectiveOpacity,
                    fontSize: effectiveFontSize,
                    fontFamily: draft.terminalFontFamily,
                    lineHeight: draft.effectiveTerminalLineHeight,
                    letterSpacing: draft.effectiveTerminalLetterSpacing
                )
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: $showCustomEditor) {
            CustomThemeEditor(draft: $draft)
        }
        .alert(
            "mrun",
            isPresented: Binding(
                get: { notice != nil },
                set: { isPresented in
                    if !isPresented { notice = nil }
                }
            )
        ) {
            Button(L10n.t("好", "OK"), role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
    }

    private var previewModel: TerminalThemePreviewModel {
        TerminalThemeRuntime.previewModel(
            theme: draft.terminalTheme,
            customThemeFile: draft.customThemeFile
        )
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("配色主题", "Color Theme"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("导入主题…", "Import Theme…")) {
                    importTheme()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                spacing: 10
            ) {
                ForEach(TerminalTheme.allCases, id: \.self) { theme in
                    themeCard(theme)
                }
            }

            HStack(spacing: 10) {
                Button(L10n.t("编辑自定义主题…", "Edit Custom Theme…")) {
                    showCustomEditor = true
                }
                .buttonStyle(.borderless)
                .font(.caption)
                if draft.terminalTheme == .custom {
                    Text(customThemeLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            sourceDescription
        }
        .settingsCard()
    }

    private var customThemeLabel: String {
        guard let path = draft.customThemeFile, !path.isEmpty else {
            return L10n.t("未选择自定义主题文件", "No custom theme file selected")
        }
        return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath).lastPathComponent
    }

    private var opacitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("背景不透明度", "Background Opacity"))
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
                    Button(L10n.t("恢复主题默认", "Reset to Theme Default")) {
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
        .settingsCard()
    }

    private var fontSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("字体", "Font"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack {
                Text(L10n.t("字体家族", "Font Family"))
                    .font(.system(size: 13))
                Spacer()
                Picker("", selection: fontFamilyBinding) {
                    Text(L10n.t("系统等宽", "System Monospace")).tag("")
                    ForEach(FontCatalog.monospacedFamilies, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }
                .labelsHidden()
                .frame(width: 230)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("字体大小", "Font Size"))
                        .font(.system(size: 13))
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
                        Button(L10n.t("恢复默认", "Reset")) {
                            draft.terminalFontSize = AppConfig.defaultTerminalFontSize
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
                Text(
                    L10n.t(
                        "范围 \(fontSizes.lowerBound)–\(fontSizes.upperBound) pt，默认 \(AppConfig.defaultTerminalFontSize) pt。仅影响终端内容。",
                        "Range \(fontSizes.lowerBound)–\(fontSizes.upperBound) pt, default \(AppConfig.defaultTerminalFontSize) pt."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("行高", "Line Height"))
                        .font(.system(size: 13))
                    Spacer()
                    Text(String(format: "%.2f", draft.effectiveTerminalLineHeight))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: lineHeightBinding,
                    in: AppConfig.minimumTerminalLineHeight...AppConfig.maximumTerminalLineHeight,
                    step: 0.05
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("字距", "Letter Spacing"))
                        .font(.system(size: 13))
                    Spacer()
                    Text(String(format: "%.2f pt", draft.effectiveTerminalLetterSpacing))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: letterSpacingBinding,
                    in: AppConfig.minimumTerminalLetterSpacing...AppConfig.maximumTerminalLetterSpacing,
                    step: 0.25
                )
            }

            Toggle(L10n.t("启用连字", "Enable Ligatures"), isOn: $draft.terminalLigatures)
                .toggleStyle(.switch)
        }
        .settingsCard()
    }

    private var terminalOptionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("终端选项", "Terminal Options"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Toggle(L10n.t("选中即复制", "Copy on Select"), isOn: $draft.copyOnSelect)
                .toggleStyle(.switch)
            Toggle(L10n.t("粘贴前确认", "Confirm Paste"), isOn: $draft.pasteConfirmation)
                .toggleStyle(.switch)
            Toggle(L10n.t("保存终端输出到日志文件", "Save Terminal Output to Log File"), isOn: $draft.terminalLoggingEnabled)
                .toggleStyle(.switch)
            Text(
                L10n.t(
                    "日志保存在 ~/Library/Logs/mrun/，可在状态栏复制当前服务日志。",
                    "Logs are stored in ~/Library/Logs/mrun/ and can be copied from the status bar."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .settingsCard()
    }

    private func themeCard(_ theme: TerminalTheme) -> some View {
        let selected = draft.terminalTheme == theme
        let model = TerminalThemeRuntime.previewModel(
            theme: theme,
            customThemeFile: draft.customThemeFile
        )
        let background = Color(nsColor: model.background)
        let foreground = Color(nsColor: model.foreground)

        return Button {
            draft.terminalTheme = theme
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(themeTitle(theme))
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
                        Text(themeSubtitle(theme))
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
                            : Color(nsColor: .windowBackgroundColor).opacity(0.65)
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
        .accessibilityLabel(L10n.t("主题 \(themeTitle(theme))", "Theme \(themeTitle(theme))"))
    }

    private func themeTitle(_ theme: TerminalTheme) -> String {
        switch theme {
        case .system: return L10n.t("跟随系统", "System")
        case .monokai: return "Monokai"
        case .matrix: return "Matrix"
        case .custom: return L10n.t("自定义", "Custom")
        }
    }

    private func themeSubtitle(_ theme: TerminalTheme) -> String {
        switch theme {
        case .system: return L10n.t("跟随 macOS", "Follows macOS")
        case .monokai: return "Monokai.terminal"
        case .matrix: return L10n.t("内置 Matrix", "Built-in Matrix")
        case .custom:
            if let path = draft.customThemeFile, !path.isEmpty {
                return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath).lastPathComponent
            }
            return L10n.t("导入或编辑主题", "Import or edit")
        }
    }

    private var sourceDescription: some View {
        let resolved = TerminalThemeRuntime.resolvedPalette(
            theme: draft.terminalTheme,
            customThemeFile: draft.customThemeFile
        )
        return Group {
            if let resolved {
                HStack(spacing: 5) {
                    Image(systemName: resolved.sourceURL == nil ? "paintbrush" : "doc.text")
                    if let sourceURL = resolved.sourceURL {
                        Text(L10n.t("读取自 \(sourceURL.lastPathComponent)", "Loaded from \(sourceURL.lastPathComponent)"))
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(sourceURL.deletingLastPathComponent().path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.tertiary)
                    } else if draft.terminalTheme == .custom {
                        Text(L10n.t("未找到自定义主题文件，已回退到 Monokai", "Custom theme file missing; falling back to Monokai"))
                    } else if draft.terminalTheme == .monokai {
                        Text(L10n.t("内置 Monokai 配色（未找到 Monokai.terminal，使用等价内置值）", "Built-in Monokai colors"))
                    } else {
                        Text(L10n.t("内置 Matrix 配色", "Built-in Matrix colors"))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(resolved.sourceURL?.path ?? themeTitle(draft.terminalTheme))
            } else {
                Text(L10n.t("跟随 macOS 当前的浅色 / 深色外观。", "Follows the current macOS light / dark appearance."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func importTheme() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("导入 Terminal 主题", "Import Terminal Theme")
        panel.prompt = L10n.t("导入", "Import")
        panel.allowedContentTypes = [
            UTType(filenameExtension: "terminal"),
            UTType(filenameExtension: "itermcolors"),
        ].compactMap { $0 }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try TerminalProfileLoader.load(from: url)
            let directory = TerminalProfileLoader.customThemesDirectory()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            TerminalThemeRuntime.invalidateTheme(path: destination.path)
            draft.terminalTheme = .custom
            draft.customThemeFile = destination.path
        } catch {
            notice = L10n.t(
                "导入主题失败：\(error.localizedDescription)",
                "Failed to import theme: \(error.localizedDescription)"
            )
        }
    }
}

private struct CustomThemeEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: AppConfig
    @State private var background: NSColor
    @State private var foreground: NSColor
    @State private var cursor: NSColor
    @State private var selection: NSColor
    @State private var ansi: [NSColor]
    @State private var errorMessage: String?

    init(draft: Binding<AppConfig>) {
        self._draft = draft
        let profile = Self.initialProfile(for: draft.wrappedValue)
        _background = State(initialValue: profile.background)
        _foreground = State(initialValue: profile.foreground)
        _cursor = State(initialValue: profile.cursor)
        _selection = State(initialValue: profile.selectionBackground)
        _ansi = State(initialValue: profile.ansi)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.t("编辑自定义主题", "Edit Custom Theme"))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L10n.t("基础颜色", "Base Colors"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10),
                        ],
                        spacing: 10
                    ) {
                        colorRow(L10n.t("背景", "Background"), color: $background)
                        colorRow(L10n.t("前景", "Foreground"), color: $foreground)
                        colorRow(L10n.t("光标", "Cursor"), color: $cursor)
                        colorRow(L10n.t("选区", "Selection"), color: $selection)
                    }

                    Text(L10n.t("ANSI 颜色", "ANSI Colors"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                        spacing: 8
                    ) {
                        ForEach(ansi.indices, id: \.self) { index in
                            HStack(spacing: 6) {
                                Text("\(index)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 16, alignment: .leading)
                                ColorPicker("", selection: ansiBinding(index))
                                    .labelsHidden()
                            }
                            .settingsCard()
                        }
                    }
                }
                .padding(18)
            }

            Divider()

            HStack {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Spacer()
                Button(L10n.t("取消", "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(L10n.t("保存主题", "Save Theme")) {
                    save()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 560, height: 520)
    }

    private func colorRow(_ title: String, color: Binding<NSColor>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
            Spacer()
            ColorPicker("", selection: colorBinding(color))
                .labelsHidden()
        }
        .settingsCard()
    }

    private func colorBinding(_ color: Binding<NSColor>) -> Binding<SwiftUI.Color> {
        Binding(
            get: { SwiftUI.Color(nsColor: color.wrappedValue) },
            set: { color.wrappedValue = NSColor($0) }
        )
    }

    private func ansiBinding(_ index: Int) -> Binding<SwiftUI.Color> {
        Binding(
            get: {
                guard ansi.indices.contains(index) else { return .black }
                return SwiftUI.Color(nsColor: ansi[index])
            },
            set: { newValue in
                guard ansi.indices.contains(index) else { return }
                ansi[index] = NSColor(newValue)
            }
        )
    }

    private func save() {
        let profile = TerminalProfile(
            name: "Custom",
            background: background,
            foreground: foreground,
            cursor: cursor,
            selectionBackground: selection,
            selectionForeground: foreground,
            ansi: ansi
        )
        do {
            let data = try TerminalProfileLoader.encodeITermColors(profile)
            let directory = TerminalProfileLoader.customThemesDirectory()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent("Custom.itermcolors")
            try data.write(to: destination, options: .atomic)
            TerminalThemeRuntime.invalidateTheme(path: destination.path)
            draft.terminalTheme = .custom
            draft.customThemeFile = destination.path
            dismiss()
        } catch {
            errorMessage = L10n.t(
                "保存主题失败：\(error.localizedDescription)",
                "Failed to save theme: \(error.localizedDescription)"
            )
        }
    }

    private static func initialProfile(for config: AppConfig) -> TerminalProfile {
        if let path = config.customThemeFile, !path.isEmpty {
            let url = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
            if let loaded = try? TerminalProfileLoader.load(from: url) {
                return loaded
            }
        }
        if let url = TerminalProfileLoader.profileURL(named: "Monokai"),
           let loaded = try? TerminalProfileLoader.load(from: url) {
            return loaded
        }
        let hexes: [UInt32] = [
            0x000000, 0xFF136E, 0xA2E600, 0xE6DD65,
            0x2236FD, 0xB078FF, 0x59D9F3, 0xF2F0F3,
            0xFFFFFF, 0xFF136E, 0xA2E600, 0xE6DD65,
            0x2236FD, 0xB078FF, 0x59D9F3, 0xF0F0F0,
        ]
        return TerminalProfile(
            name: "Custom",
            background: nsColor(hex: 0x000000, alpha: 0.75),
            foreground: nsColor(hex: 0xFFFFFF),
            cursor: nsColor(hex: 0xFFFFFF),
            selectionBackground: nsColor(hex: 0x8F9092),
            selectionForeground: nsColor(hex: 0xFFFFFF),
            ansi: hexes.map { nsColor(hex: $0) }
        )
    }

    private static func nsColor(hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

private struct ThemePreview: View {
    let model: TerminalThemePreviewModel
    let opacity: Double
    let fontSize: Int
    var fontFamily: String? = nil
    var lineHeight: Double = AppConfig.defaultTerminalLineHeight
    var letterSpacing: Double = AppConfig.defaultTerminalLetterSpacing

    private var previewFontSize: CGFloat {
        min(
            max(CGFloat(fontSize), CGFloat(AppConfig.minimumTerminalFontSize)),
            CGFloat(AppConfig.maximumTerminalFontSize)
        )
    }

    private var previewFont: Font {
        if let family = fontFamily, !family.isEmpty {
            return .custom(family, size: previewFontSize)
        }
        return .system(size: previewFontSize, design: .monospaced)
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
                        .font(previewFont.weight(.bold))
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
                .font(previewFont)
                .kerning(CGFloat(letterSpacing))
                .lineSpacing(max(0, CGFloat(lineHeight - 1) * previewFontSize))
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

private struct EnvironmentEditor: View {
    let title: String
    @Binding var entries: [EnvironmentEntry]
    var hint: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    entries.append(EnvironmentEntry(key: "", value: ""))
                } label: {
                    Label(L10n.t("添加变量", "Add Variable"), systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }

            if let hint {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if entries.isEmpty {
                Text(L10n.t("暂无环境变量", "No environment variables"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach($entries) { $entry in
                    environmentRow($entry)
                }
            }
        }
    }

    private func environmentRow(_ entry: Binding<EnvironmentEntry>) -> some View {
        let value = entry.wrappedValue
        let keyTrimmed = value.key.trimmingCharacters(in: .whitespacesAndNewlines)
        let valueTrimmed = value.value.trimmingCharacters(in: .whitespacesAndNewlines)
        let showWarning = value.enabled
            && !(keyTrimmed.isEmpty && valueTrimmed.isEmpty)
            && !EnvironmentResolver.isValidKey(keyTrimmed)
        return HStack(spacing: 6) {
            Toggle("", isOn: entry.enabled)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .controlSize(.small)
            TextField("KEY", text: entry.key)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 170)
            Text("=")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("value", text: entry.value)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
            if showWarning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(
                        L10n.t(
                            "变量名只能包含字母、数字和下划线，且不能以数字开头。",
                            "Variable names may only contain letters, digits, and underscores, and cannot start with a digit."
                        )
                    )
            }
            Button(role: .destructive) {
                if let index = entries.firstIndex(where: { $0.id == value.id }) {
                    entries.remove(at: index)
                }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct WorkspaceEditor: View {
    @Binding var workspace: Workspace
    let nameFocus: FocusState<SettingsField?>.Binding
    @State private var draggingServiceID: UUID?
    @State private var dropTargetServiceID: UUID?
    @State private var importDirectory: String?
    @State private var importScripts: [PackageScript] = []
    @State private var importSelection: Set<String> = []
    @State private var showImportSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("标签名称", "Workspace Name"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(L10n.t("例如 My Project", "e.g. My Project"), text: $workspace.name)
                        .textFieldStyle(.roundedBorder)
                        .focused(nameFocus, equals: .workspaceName)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("项目默认命令", "Default Command"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("pnpm dev", text: $workspace.defaultCommand)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                    Text(
                        L10n.t(
                            "服务命令留空时使用此命令。",
                            "Used when a service command is left empty."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }

                EnvironmentEditor(
                    title: L10n.t("项目环境变量", "Workspace Environment"),
                    entries: $workspace.environment,
                    hint: L10n.t(
                        "对所有服务生效；服务级变量会覆盖同名项。",
                        "Applies to every service; service variables override matching keys."
                    )
                )

                Divider()

                HStack {
                    Text(L10n.t("服务", "Services"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(L10n.t("拖拽排序", "Drag to reorder"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button {
                        chooseImportDirectory()
                    } label: {
                        Label(L10n.t("从目录导入…", "Import from Folder…"), systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderless)
                    Button {
                        addService()
                    } label: {
                        Label(L10n.t("添加服务", "Add Service"), systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                }

                ForEach($workspace.services) { $service in
                    ServiceEditor(
                        service: $service,
                        workspaceDefaultCommand: workspace.defaultCommand,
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
        .sheet(isPresented: $showImportSheet) {
            ImportScriptsSheet(
                directory: importDirectory ?? "",
                scripts: importScripts,
                selection: $importSelection,
                onCancel: {
                    showImportSheet = false
                },
                onImport: {
                    importSelectedScripts()
                }
            )
        }
    }

    private func addService() {
        workspace.services.append(
            Service(
                name: L10n.t("新服务", "New Service"),
                directory: workspace.services.last?.directory ?? "~/Sites",
                command: ""
            )
        )
    }

    private func chooseImportDirectory() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("选择项目目录", "Choose Project Folder")
        panel.prompt = L10n.t("导入", "Import")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path
        let scripts = PackageJSONInspector.scripts(inDirectory: path) ?? []
        if scripts.isEmpty {
            let command = PackageJSONInspector.command(for: "dev", directory: path)
            workspace.services.append(
                Service(
                    name: url.lastPathComponent,
                    directory: path,
                    command: command
                )
            )
            return
        }
        importDirectory = path
        importScripts = scripts
        importSelection = PackageJSONInspector.preferredSelection(scripts)
        showImportSheet = true
    }

    private func importSelectedScripts() {
        guard let directory = importDirectory else { return }
        for script in importScripts where importSelection.contains(script.name) {
            let command = PackageJSONInspector.command(for: script.name, directory: directory)
            workspace.services.append(
                Service(
                    name: script.name,
                    directory: directory,
                    command: command
                )
            )
        }
        showImportSheet = false
    }
}

private struct ImportScriptsSheet: View {
    let directory: String
    let scripts: [PackageScript]
    @Binding var selection: Set<String>
    let onCancel: () -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("从 package.json 导入", "Import from package.json"))
                .font(.system(size: 15, weight: .semibold))
            Text(directory)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(scripts) { script in
                        Toggle(isOn: selectionBinding(script.name)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(script.name)
                                    .font(.system(size: 13, weight: .medium))
                                Text(script.command)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .padding(4)
            }
            .frame(maxHeight: 260)

            HStack {
                Spacer()
                Button(L10n.t("取消", "Cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(
                    L10n.t("导入所选 (\(selection.count))", "Import Selected (\(selection.count))"),
                    action: onImport
                )
                .keyboardShortcut(.defaultAction)
                .disabled(selection.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 480, height: 380)
    }

    private func selectionBinding(_ name: String) -> Binding<Bool> {
        Binding(
            get: { selection.contains(name) },
            set: { isOn in
                if isOn {
                    selection.insert(name)
                } else {
                    selection.remove(name)
                }
            }
        )
    }
}

private struct ServiceEditor: View {
    @Binding var service: Service
    let workspaceDefaultCommand: String
    let isDropTarget: Bool
    let onDragStarted: () -> Void
    let onDelete: () -> Void

    private var commandPlaceholder: String {
        let fallback = workspaceDefaultCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        if fallback.isEmpty {
            return "pnpm dev"
        }
        return L10n.t("留空使用：\(fallback)", "Empty uses: \(fallback)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            gridRows
            EnvironmentEditor(
                title: L10n.t("服务环境变量", "Service Environment"),
                entries: $service.environment,
                hint: L10n.t("覆盖项目级同名变量。", "Overrides workspace variables with the same key.")
            )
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

    private var headerRow: some View {
        HStack {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isDropTarget ? Color.accentColor : Color.secondary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
                .help(L10n.t("拖拽调整顺序", "Drag to reorder"))
                .onDrag {
                    onDragStarted()
                    return NSItemProvider(object: service.id.uuidString as NSString)
                }
            Toggle(L10n.t("启用", "Enabled"), isOn: $service.enabled)
                .toggleStyle(.checkbox)
                .controlSize(.small)
            TextField(L10n.t("名称", "Name"), text: $service.name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)
            Spacer()
            scriptMenu
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L10n.t("删除服务", "Delete service"))
        }
    }

    private var scriptMenu: some View {
        let scripts = PackageJSONInspector.scripts(inDirectory: service.directory) ?? []
        return Menu {
            if scripts.isEmpty {
                Text(L10n.t("未找到 package.json scripts", "No package.json scripts found"))
            } else {
                ForEach(scripts) { script in
                    Button("\(script.name) — \(script.command)") {
                        service.command = PackageJSONInspector.command(
                            for: script.name,
                            directory: service.directory
                        )
                    }
                }
            }
        } label: {
            Image(systemName: "wand.and.stars")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L10n.t("从 package.json 选择脚本", "Pick a package.json script"))
    }

    private var gridRows: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text(L10n.t("目录", "Folder"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 7) {
                    TextField("~/Sites/project", text: $service.directory)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.t("选择…", "Choose…")) {
                        chooseDirectory()
                    }
                }
            }
            GridRow {
                Text(L10n.t("命令", "Command"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(commandPlaceholder, text: $service.command)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
            }
        }
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("选择项目目录", "Choose Project Folder")
        panel.prompt = L10n.t("选择", "Choose")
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

private struct UpdateSettingsEditor: View {
    @Binding var draft: AppConfig
    @EnvironmentObject private var updates: UpdateController

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private var lastCheckedText: String {
        guard let date = updates.lastCheckedAt else {
            return L10n.t("尚未检查", "Never")
        }
        return Self.dateFormatter.string(from: date)
    }

    private var stateText: String? {
        switch updates.state {
        case .checking:
            return L10n.t("正在检查更新…", "Checking for updates…")
        case .downloading(let manifest, let progress):
            if let progress {
                return L10n.t(
                    "正在下载 v\(manifest.normalizedVersion)… \(Int((progress * 100).rounded()))%",
                    "Downloading v\(manifest.normalizedVersion)… \(Int((progress * 100).rounded()))%"
                )
            }
            return L10n.t(
                "正在下载 v\(manifest.normalizedVersion)…",
                "Downloading v\(manifest.normalizedVersion)…"
            )
        case .paused(let manifest, _):
            return L10n.t("下载已暂停 v\(manifest.normalizedVersion)", "Download paused v\(manifest.normalizedVersion)")
        case .downloadFailed(let manifest, let message):
            return L10n.t(
                "下载 v\(manifest.normalizedVersion) 失败：\(message)",
                "Download v\(manifest.normalizedVersion) failed: \(message)"
            )
        case .installing(let manifest):
            return L10n.t("正在安装 v\(manifest.normalizedVersion)…", "Installing v\(manifest.normalizedVersion)…")
        case .upToDate:
            return L10n.t("已是最新版本", "Up to date")
        case .failed(let message):
            return L10n.t("检查失败：\(message)", "Check failed: \(message)")
        case .idle:
            return nil
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EditorHeader(
                    title: L10n.t("软件更新", "Software Update"),
                    subtitle: L10n.t(
                        "mrun 会从 GitHub Releases 获取新版本。",
                        "mrun fetches new versions from GitHub Releases."
                    )
                )

                autoUpdateCard
                statusCard
                historySection
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var autoUpdateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $draft.autoUpdate) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("自动更新", "Automatic Updates"))
                        .font(.system(size: 13, weight: .medium))
                    Text(
                        L10n.t(
                            "启动时检查新版本，发现后提示下载安装；下载过程显示进度，安装完成后自动重启并恢复运行中的服务。",
                            "Check for updates on launch, show download progress, and restart with running services restored."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)

            Text(
                L10n.t(
                    "关闭后不再自动检查新版本，仍可手动检查更新。在更新提示里点击「不再提醒」也会自动关闭这个开关。",
                    "When off, mrun stops checking automatically; you can still check manually. Choosing \"Don't Remind\" in the update prompt also turns this off."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .settingsCard()
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("上次检查", "Last Checked"))
                    .font(.system(size: 13))
                Spacer()
                Text(lastCheckedText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let stateText {
                Text(stateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button {
                    Task {
                        await updates.checkForUpdates(userInitiated: true)
                    }
                } label: {
                    Label(L10n.t("立即检查更新", "Check for Updates Now"), systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(updates.isBusy)

                if updates.hasPendingDownload {
                    Button(L10n.t("继续下载", "Resume Download")) {
                        updates.retryDownload()
                    }
                }

                Spacer()
            }
        }
        .settingsCard()
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("更新日志", "Update History"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            if updates.history.isEmpty {
                Text(L10n.t("暂无更新记录。", "No update history yet."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .settingsCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(updates.history.prefix(30).enumerated()), id: \.element.id) { index, entry in
                        historyRow(entry)
                        if index < min(updates.history.count, 30) - 1 {
                            Divider()
                        }
                    }
                }
                .settingsCard()
            }
        }
    }

    private func historyRow(_ entry: UpdateLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(entry.title)
                    .font(.system(size: 12, weight: .medium))
                if let version = entry.version {
                    Text("v\(version)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(Self.dateFormatter.string(from: entry.date))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            if let detail = entry.detail?.trimmingCharacters(in: .whitespacesAndNewlines),
               !detail.isEmpty {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
        }
        .padding(.vertical, 7)
    }
}
