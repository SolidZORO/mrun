import AppKit
import Combine
import Foundation
import MRunCore

private struct UpdateResumeState: Codable {
    var serviceIDs: [UUID]
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var config: AppConfig
    @Published private(set) var sessions: [UUID: TerminalSession] = [:]
    @Published var notice: String?
    @Published var searchRequestID = 0

    let store: ConfigStore
    private var sessionObservers: [UUID: AnyCancellable] = [:]
    private var didPerformLaunchTasks = false

    init(store: ConfigStore = ConfigStore()) {
        self.store = store
        let loaded = store.loadOrCreate()
        self.config = loaded.config
        self.notice = loaded.notice
        applyRuntimeGlobals(loaded.config)
        buildSessions()
        observeSessions()
        normalizeSelections()
        persist()
    }

    var configPath: String {
        store.url.path
    }

    var selectedWorkspaceID: UUID? {
        config.selectedWorkspaceID
    }

    var selectedWorkspace: Workspace? {
        guard let selectedWorkspaceID else { return nil }
        return config.workspaces.first { $0.id == selectedWorkspaceID }
    }

    var selectedServiceID: UUID? {
        guard let workspace = selectedWorkspace else { return nil }
        return config.selectedServiceByWorkspace[workspace.id.uuidString]
    }

    var activeSession: TerminalSession? {
        guard let selectedServiceID else { return nil }
        return sessions[selectedServiceID]
    }

    var splitMode: SplitMode {
        config.splitMode
    }

    func cycleSplitMode() {
        config.splitMode = config.splitMode.next
        persist()
    }

    var isWindowTransparent: Bool {
        config.isTerminalBackgroundTranslucent
    }

    func workspace(_ workspaceID: UUID) -> Workspace? {
        config.workspaces.first { $0.id == workspaceID }
    }

    func selectedServiceID(in workspaceID: UUID) -> UUID? {
        guard let workspace = workspace(workspaceID),
              let selected = config.selectedServiceByWorkspace[workspace.id.uuidString],
              workspace.services.contains(where: { $0.id == selected }) else {
            return workspace(workspaceID)?.services.first?.id
        }
        return selected
    }

    func session(in workspaceID: UUID) -> TerminalSession? {
        guard let serviceID = selectedServiceID(in: workspaceID) else { return nil }
        return sessions[serviceID]
    }

    func selectWorkspace(_ workspaceID: UUID) {
        guard config.workspaces.contains(where: { $0.id == workspaceID }) else { return }
        guard config.selectedWorkspaceID != workspaceID else { return }
        config.selectedWorkspaceID = workspaceID
        config.normalizeSelections()
        persist()
    }

    func selectService(_ serviceID: UUID, in workspaceID: UUID) {
        guard let workspace = workspace(workspaceID),
              workspace.services.contains(where: { $0.id == serviceID }) else {
            return
        }
        guard config.selectedServiceByWorkspace[workspaceID.uuidString] != serviceID else { return }
        config.selectedServiceByWorkspace[workspaceID.uuidString] = serviceID
        persist()
    }

    func selectService(at index: Int, in workspaceID: UUID) {
        guard let workspace = workspace(workspaceID),
              workspace.services.indices.contains(index) else { return }
        selectService(workspace.services[index].id, in: workspaceID)
    }

    func selectAdjacentWorkspace(offset: Int) {
        guard !config.workspaces.isEmpty else { return }
        let currentIndex = config.workspaces.firstIndex { $0.id == selectedWorkspaceID } ?? 0
        let count = config.workspaces.count
        let nextIndex = ((currentIndex + offset) % count + count) % count
        selectWorkspace(config.workspaces[nextIndex].id)
    }

    func setTerminalTheme(_ theme: TerminalTheme) {
        guard config.terminalTheme != theme else { return }
        config.terminalTheme = theme
        persist()
        for session in sessions.values {
            session.applyTheme(theme, backgroundOpacity: config.terminalBackgroundOpacity)
        }
    }

    func setAutoUpdate(_ enabled: Bool) {
        guard config.autoUpdate != enabled else { return }
        config.autoUpdate = enabled
        persist()
    }

    func setShowMenuBarIcon(_ enabled: Bool) {
        guard config.showMenuBarIcon != enabled else { return }
        config.showMenuBarIcon = enabled
        AppDelegate.keepAliveInMenuBar = enabled
        persist()
    }

    func reapplySystemTerminalTheme() {
        guard config.terminalTheme == .system else { return }
        for session in sessions.values {
            session.applyTheme(.system, backgroundOpacity: config.terminalBackgroundOpacity)
        }
    }

    func setEnabled(
        _ enabled: Bool,
        workspaceID: UUID,
        serviceID: UUID
    ) {
        guard let workspaceIndex = config.workspaces.firstIndex(where: { $0.id == workspaceID }),
              let serviceIndex = config.workspaces[workspaceIndex].services.firstIndex(where: { $0.id == serviceID }),
              config.workspaces[workspaceIndex].services[serviceIndex].enabled != enabled else {
            return
        }

        config.workspaces[workspaceIndex].services[serviceIndex].enabled = enabled
        persist()

        if enabled {
            sessions[serviceID]?.start()
        } else {
            sessions[serviceID]?.stop()
        }
    }

    func startWorkspace(_ workspaceID: UUID) {
        guard let workspace = workspace(workspaceID) else { return }
        for service in workspace.services where service.enabled {
            sessions[service.id]?.start()
        }
    }

    func restartWorkspace(_ workspaceID: UUID) {
        guard let workspace = workspace(workspaceID) else { return }
        for service in workspace.services where service.enabled {
            sessions[service.id]?.restart()
        }
    }

    func stopWorkspace(_ workspaceID: UUID) {
        guard let workspace = workspace(workspaceID) else { return }
        for service in workspace.services {
            sessions[service.id]?.stop()
        }
    }

    func startSelectedWorkspace() {
        guard let selectedWorkspaceID else { return }
        startWorkspace(selectedWorkspaceID)
    }

    func restartSelectedWorkspace() {
        guard let selectedWorkspaceID else { return }
        restartWorkspace(selectedWorkspaceID)
    }

    func stopSelectedWorkspace() {
        guard let selectedWorkspaceID else { return }
        stopWorkspace(selectedWorkspaceID)
    }

    func isWorkspaceRunning(_ workspace: Workspace) -> Bool {
        workspace.services.contains { sessions[$0.id]?.isActive == true }
    }

    func runningCount(in workspace: Workspace) -> Int {
        workspace.services.filter { sessions[$0.id]?.isActive == true }.count
    }

    func hasActiveServices(in workspace: Workspace) -> Bool {
        workspace.services.contains { sessions[$0.id]?.isActive == true }
    }

    func duplicateWorkspace(_ workspaceID: UUID) {
        guard let workspace = workspace(workspaceID) else { return }
        let copy = workspace.duplicate(nameSuffix: L10n.t("副本", "Copy"))
        config.workspaces.append(copy)
        config.selectedWorkspaceID = copy.id
        addSessions(for: copy)
        config.normalizeSelections()
        observeSessions()
        persist()
    }

    func closeWorkspace(_ workspaceID: UUID) {
        guard config.workspaces.count > 1,
              let workspace = config.workspaces.first(where: { $0.id == workspaceID }) else {
            return
        }

        for service in workspace.services {
            sessions[service.id]?.shutdownSynchronously()
            sessions.removeValue(forKey: service.id)
        }
        observeSessions()
        config.workspaces.removeAll { $0.id == workspaceID }
        config.selectedWorkspaceID = config.workspaces.first?.id
        normalizeSelections()
        persist()
    }

    func requestTerminalSearch() {
        searchRequestID += 1
    }

    func clearActiveTerminal() {
        activeSession?.clearTerminal()
    }

    func copyActiveServiceLog() {
        guard let session = activeSession else { return }
        if !session.copyLogToPasteboard() {
            notice = L10n.t("当前服务还没有可复制的日志。", "There is no log to copy yet.")
        }
    }

    func performShortcut(_ action: ShortcutAction, workspaceID: UUID? = nil) {
        let targetWorkspaceID = workspaceID ?? selectedWorkspaceID
        switch action {
        case .startWorkspace:
            if let targetWorkspaceID { startWorkspace(targetWorkspaceID) }
        case .restartWorkspace:
            if let targetWorkspaceID { restartWorkspace(targetWorkspaceID) }
        case .stopWorkspace:
            if let targetWorkspaceID { stopWorkspace(targetWorkspaceID) }
        case .newWorkspace:
            NotificationCenter.default.post(name: .mrunNewWorkspace, object: nil)
        case .closeWorkspace:
            if let targetWorkspaceID { closeWorkspace(targetWorkspaceID) }
        case .previousWorkspace:
            selectAdjacentWorkspace(offset: -1)
        case .nextWorkspace:
            selectAdjacentWorkspace(offset: 1)
        case .openSettings:
            NotificationCenter.default.post(name: .mrunOpenSettings, object: nil)
        case .cycleSplitMode:
            cycleSplitMode()
        case .searchTerminal:
            requestTerminalSearch()
        case .clearTerminal:
            clearActiveTerminal()
        case .copyLog:
            copyActiveServiceLog()
        case .selectService1, .selectService2, .selectService3,
             .selectService4, .selectService5, .selectService6,
             .selectService7, .selectService8, .selectService9:
            if let index = action.serviceIndex, let targetWorkspaceID {
                selectService(at: index - 1, in: targetWorkspaceID)
            }
        }
    }

    func applyConfig(_ newConfig: AppConfig) {
        let previousConfig = config
        var nextConfig = newConfig
        nextConfig.normalizeSelections()
        applyRuntimeGlobals(nextConfig)

        let previousSessions = sessions
        let previousWorkspaceByService = Dictionary(
            uniqueKeysWithValues: previousConfig.workspaces.flatMap { workspace in
                workspace.services.map { ($0.id, workspace) }
            }
        )
        let newWorkspaceByService = Dictionary(
            uniqueKeysWithValues: nextConfig.workspaces.flatMap { workspace in
                workspace.services.map { ($0.id, workspace) }
            }
        )

        var nextSessions: [UUID: TerminalSession] = [:]
        for (serviceID, oldSession) in previousSessions {
            guard let newWorkspace = newWorkspaceByService[serviceID],
                  let rawService = newWorkspace.services.first(where: { $0.id == serviceID }) else {
                oldSession.shutdownSynchronously()
                continue
            }
            let resolvedService = Self.resolvedService(rawService, in: newWorkspace)
            let previousWorkspace = previousWorkspaceByService[serviceID]
            let launchChanged = !oldSession.service.hasSameLaunchDefinition(as: resolvedService)
                || previousWorkspace?.environment != newWorkspace.environment

            if launchChanged {
                oldSession.shutdownSynchronously()
                continue
            }

            oldSession.update(
                service: resolvedService,
                workspaceName: newWorkspace.name,
                workspaceEnvironment: newWorkspace.environment
            )
            nextSessions[serviceID] = oldSession
        }

        for workspace in nextConfig.workspaces {
            for rawService in workspace.services where nextSessions[rawService.id] == nil {
                nextSessions[rawService.id] = makeSession(
                    service: Self.resolvedService(rawService, in: workspace),
                    workspace: workspace,
                    config: nextConfig
                )
            }
        }

        config = nextConfig
        sessions = nextSessions
        let nextOptions = SessionOptions(config: nextConfig)
        let optionsChanged = SessionOptions(config: previousConfig) != nextOptions
        let themeChanged = previousConfig.terminalTheme != nextConfig.terminalTheme
            || previousConfig.terminalBackgroundOpacity != nextConfig.terminalBackgroundOpacity
            || previousConfig.customThemeFile != nextConfig.customThemeFile
        for session in sessions.values {
            if optionsChanged {
                session.applyOptions(nextOptions)
            }
            if themeChanged {
                session.applyTheme(
                    nextConfig.terminalTheme,
                    backgroundOpacity: nextConfig.terminalBackgroundOpacity
                )
            }
        }
        observeSessions()
        normalizeSelections()
        persist()
    }

    func performLaunchTasks() {
        guard !didPerformLaunchTasks else { return }
        didPerformLaunchTasks = true
        let resumed = resumeAfterUpdateIfNeeded()
        if !resumed, config.autoStartOnLaunch {
            for workspace in config.workspaces {
                startWorkspace(workspace.id)
            }
        }
    }

    func prepareForUpdateRelaunch() {
        let runningIDs = sessions
            .filter { $0.value.isActive }
            .map(\.key)
        guard !runningIDs.isEmpty else {
            try? FileManager.default.removeItem(at: updateResumeURL)
            return
        }
        do {
            let directory = updateResumeURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(UpdateResumeState(serviceIDs: runningIDs))
            try data.write(to: updateResumeURL, options: .atomic)
        } catch {
            return
        }
    }

    @discardableResult
    func resumeAfterUpdateIfNeeded() -> Bool {
        guard let data = try? Data(contentsOf: updateResumeURL) else { return false }
        try? FileManager.default.removeItem(at: updateResumeURL)
        guard let state = try? JSONDecoder().decode(UpdateResumeState.self, from: data) else {
            return false
        }
        var resumedAny = false
        for serviceID in state.serviceIDs {
            guard let session = sessions[serviceID], session.service.enabled else { continue }
            session.start()
            resumedAny = true
        }
        return resumedAny
    }

    private var updateResumeURL: URL {
        store.url
            .deletingLastPathComponent()
            .appendingPathComponent("resume-after-update.json")
    }

    private func applyRuntimeGlobals(_ config: AppConfig) {
        L10n.language = config.language
        TerminalThemeRuntime.customThemeFile = config.customThemeFile
        AppDelegate.keepAliveInMenuBar = config.showMenuBarIcon
    }

    private static func resolvedService(_ service: Service, in workspace: Workspace) -> Service {
        var resolved = service
        resolved.command = workspace.effectiveCommand(for: service)
        return resolved
    }

    private func makeSession(
        service: Service,
        workspace: Workspace,
        config: AppConfig
    ) -> TerminalSession {
        TerminalSession(
            service: service,
            workspaceName: workspace.name,
            workspaceEnvironment: workspace.environment,
            theme: config.terminalTheme,
            backgroundOpacity: config.terminalBackgroundOpacity,
            options: SessionOptions(config: config)
        )
    }

    private func addSessions(for workspace: Workspace) {
        for rawService in workspace.services {
            sessions[rawService.id] = makeSession(
                service: Self.resolvedService(rawService, in: workspace),
                workspace: workspace,
                config: config
            )
        }
    }

    private func buildSessions() {
        var initial: [UUID: TerminalSession] = [:]
        for workspace in config.workspaces {
            for rawService in workspace.services {
                initial[rawService.id] = makeSession(
                    service: Self.resolvedService(rawService, in: workspace),
                    workspace: workspace,
                    config: config
                )
            }
        }
        sessions = initial
    }

    private func observeSessions() {
        sessionObservers = [:]
        for (serviceID, session) in sessions {
            let cancellable = session.objectWillChange.sink { [weak self] _ in
                Task { @MainActor in
                    self?.objectWillChange.send()
                }
            }
            sessionObservers[serviceID] = cancellable
        }
    }

    private func normalizeSelections() {
        config.normalizeSelections()
    }

    private func persist() {
        do {
            try store.save(config)
        } catch {
            notice = "\(L10n.t("无法保存配置", "Failed to save config"))：\(error.localizedDescription)"
        }
    }
}
