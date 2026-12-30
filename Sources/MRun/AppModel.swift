import Combine
import Foundation
import MRunCore

private struct UpdateResumeState: Codable {
    var serviceIDs: [UUID]
}

enum SplitMode: Equatable {
    case off
    case vertical
    case horizontal

    var next: SplitMode {
        switch self {
        case .off:
            return .vertical
        case .vertical:
            return .horizontal
        case .horizontal:
            return .off
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var config: AppConfig
    @Published private(set) var sessions: [UUID: TerminalSession] = [:]
    @Published var notice: String?
    @Published var splitMode: SplitMode = .off

    let store: ConfigStore
    private var sessionObservers: [UUID: AnyCancellable] = [:]

    init(store: ConfigStore = ConfigStore()) {
        self.store = store
        let loaded = store.loadOrCreate()
        self.config = loaded.config
        self.notice = loaded.notice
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

    func session(for workspace: Workspace) -> TerminalSession? {
        guard let serviceID = config.selectedServiceByWorkspace[workspace.id.uuidString] else {
            return nil
        }
        return sessions[serviceID]
    }

    func cycleSplitMode() {
        splitMode = splitMode.next
    }

    var isWindowTransparent: Bool {
        config.isTerminalBackgroundTranslucent
    }

    func selectWorkspace(_ workspaceID: UUID) {
        config.selectedWorkspaceID = workspaceID
        config.normalizeSelections()
        persist()
    }

    func selectService(_ serviceID: UUID, in workspaceID: UUID) {
        config.selectedServiceByWorkspace[workspaceID.uuidString] = serviceID
        persist()
    }

    func setTerminalTheme(_ theme: TerminalTheme) {
        guard config.terminalTheme != theme else { return }
        config.terminalTheme = theme
        persist()
        for session in sessions.values {
            session.applyTheme(theme, backgroundOpacity: config.terminalBackgroundOpacity)
        }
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

    func startSelectedWorkspace() {
        for service in enabledServicesInSelectedWorkspace() {
            sessions[service.id]?.start()
        }
    }

    func restartSelectedWorkspace() {
        for service in enabledServicesInSelectedWorkspace() {
            sessions[service.id]?.restart()
        }
    }

    func stopSelectedWorkspace() {
        guard let workspace = selectedWorkspace else { return }
        for service in workspace.services {
            sessions[service.id]?.stop()
        }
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

    func applyConfig(_ newConfig: AppConfig) {
        let previousTheme = config.terminalTheme
        let previousBackgroundOpacity = config.terminalBackgroundOpacity
        let previousFontSize = config.effectiveTerminalFontSize
        var nextConfig = newConfig
        nextConfig.normalizeSelections()

        let newServices = Dictionary(
            uniqueKeysWithValues: nextConfig.workspaces
                .flatMap(\.services)
                .map { ($0.id, $0) }
        )

        var nextSessions: [UUID: TerminalSession] = [:]
        for (serviceID, oldSession) in sessions {
            guard let newService = newServices[serviceID] else {
                oldSession.shutdownSynchronously()
                continue
            }

            if oldSession.service.hasSameLaunchDefinition(as: newService) {
                oldSession.update(service: newService)
                nextSessions[serviceID] = oldSession
            } else {
                oldSession.shutdownSynchronously()
            }
        }

        for (serviceID, service) in newServices where nextSessions[serviceID] == nil {
            nextSessions[serviceID] = TerminalSession(
                service: service,
                theme: nextConfig.terminalTheme,
                backgroundOpacity: nextConfig.terminalBackgroundOpacity,
                fontSize: nextConfig.effectiveTerminalFontSize
            )
        }

        config = nextConfig
        sessions = nextSessions
        if previousTheme != nextConfig.terminalTheme
            || previousBackgroundOpacity != nextConfig.terminalBackgroundOpacity {
            for session in sessions.values {
                session.applyTheme(
                    nextConfig.terminalTheme,
                    backgroundOpacity: nextConfig.terminalBackgroundOpacity
                )
            }
        }
        if previousFontSize != nextConfig.effectiveTerminalFontSize {
            for session in sessions.values {
                session.applyFontSize(nextConfig.effectiveTerminalFontSize)
            }
        }
        observeSessions()
        normalizeSelections()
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

    func resumeAfterUpdateIfNeeded() {
        guard let data = try? Data(contentsOf: updateResumeURL) else { return }
        try? FileManager.default.removeItem(at: updateResumeURL)
        guard let state = try? JSONDecoder().decode(UpdateResumeState.self, from: data) else {
            return
        }
        for serviceID in state.serviceIDs {
            guard let session = sessions[serviceID], session.service.enabled else { continue }
            session.start()
        }
    }

    private var updateResumeURL: URL {
        store.url
            .deletingLastPathComponent()
            .appendingPathComponent("resume-after-update.json")
    }

    private func buildSessions() {
        var initial: [UUID: TerminalSession] = [:]
        for service in config.workspaces.flatMap(\.services) {
            initial[service.id] = TerminalSession(
                service: service,
                theme: config.terminalTheme,
                backgroundOpacity: config.terminalBackgroundOpacity,
                fontSize: config.effectiveTerminalFontSize
            )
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

    private func enabledServicesInSelectedWorkspace() -> [Service] {
        guard let workspace = selectedWorkspace else { return [] }
        return workspace.services.filter(\.enabled)
    }

    private func persist() {
        do {
            try store.save(config)
        } catch {
            notice = "无法保存配置：\(error.localizedDescription)"
        }
    }
}
