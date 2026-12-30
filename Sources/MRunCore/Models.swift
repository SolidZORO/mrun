import Foundation

public enum TerminalTheme: String, Codable, CaseIterable, Sendable {
    case system
    case monokai
    case matrix
}

public enum SplitMode: String, Codable, CaseIterable, Sendable {
    case off
    case vertical
    case horizontal

    public var next: SplitMode {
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

public struct AppConfig: Codable, Equatable, Sendable {
    public static let defaultTerminalFontSize = 12
    public static let minimumTerminalFontSize = 10
    public static let maximumTerminalFontSize = 24

    public var version: Int
    public var selectedWorkspaceID: UUID?
    public var selectedServiceByWorkspace: [String: UUID]
    public var terminalTheme: TerminalTheme
    public var terminalBackgroundOpacity: Double?
    public var terminalFontSize: Int
    public var splitMode: SplitMode
    public var autoUpdate: Bool
    public var workspaces: [Workspace]

    public init(
        version: Int = 1,
        selectedWorkspaceID: UUID? = nil,
        selectedServiceByWorkspace: [String: UUID] = [:],
        terminalTheme: TerminalTheme = .monokai,
        terminalBackgroundOpacity: Double? = nil,
        terminalFontSize: Int = AppConfig.defaultTerminalFontSize,
        splitMode: SplitMode = .off,
        autoUpdate: Bool = true,
        workspaces: [Workspace] = []
    ) {
        self.version = version
        self.selectedWorkspaceID = selectedWorkspaceID
        self.selectedServiceByWorkspace = selectedServiceByWorkspace
        self.terminalTheme = terminalTheme
        self.terminalBackgroundOpacity = terminalBackgroundOpacity
        self.terminalFontSize = terminalFontSize
        self.splitMode = splitMode
        self.autoUpdate = autoUpdate
        self.workspaces = workspaces
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case selectedWorkspaceID
        case selectedServiceByWorkspace
        case terminalTheme
        case terminalBackgroundOpacity
        case terminalFontSize
        case splitMode
        case autoUpdate
        case workspaces
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        selectedWorkspaceID = try container.decodeIfPresent(UUID.self, forKey: .selectedWorkspaceID)
        selectedServiceByWorkspace = try container.decodeIfPresent(
            [String: UUID].self,
            forKey: .selectedServiceByWorkspace
        ) ?? [:]
        terminalTheme = try container.decodeIfPresent(
            TerminalTheme.self,
            forKey: .terminalTheme
        ) ?? .monokai
        terminalBackgroundOpacity = try container.decodeIfPresent(
            Double.self,
            forKey: .terminalBackgroundOpacity
        )
        terminalFontSize = try container.decodeIfPresent(
            Int.self,
            forKey: .terminalFontSize
        ) ?? Self.defaultTerminalFontSize
        splitMode = try container.decodeIfPresent(
            SplitMode.self,
            forKey: .splitMode
        ) ?? .off
        autoUpdate = try container.decodeIfPresent(
            Bool.self,
            forKey: .autoUpdate
        ) ?? true
        workspaces = try container.decode([Workspace].self, forKey: .workspaces)
    }

    public var effectiveTerminalFontSize: Int {
        min(
            max(terminalFontSize, Self.minimumTerminalFontSize),
            Self.maximumTerminalFontSize
        )
    }

    public mutating func normalizeSelections() {
        if let selectedWorkspaceID,
           let workspace = workspaces.first(where: { $0.id == selectedWorkspaceID }) {
            self.selectedWorkspaceID = workspace.id
        } else {
            selectedWorkspaceID = workspaces.first?.id
        }

        var normalized: [String: UUID] = [:]
        for workspace in workspaces {
            let key = workspace.id.uuidString
            if let selectedServiceID = selectedServiceByWorkspace[key],
               workspace.services.contains(where: { $0.id == selectedServiceID }) {
                normalized[key] = selectedServiceID
            } else if let firstServiceID = workspace.services.first?.id {
                normalized[key] = firstServiceID
            }
        }
        selectedServiceByWorkspace = normalized
    }
}

public struct Workspace: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var services: [Service]

    public init(id: UUID = UUID(), name: String, services: [Service]) {
        self.id = id
        self.name = name
        self.services = services
    }
}

public struct Service: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var directory: String
    public var command: String
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        directory: String,
        command: String = "pnpm dev",
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.directory = directory
        self.command = command
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case directory
        case command
        case enabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        directory = try container.decode(String.self, forKey: .directory)
        command = try container.decodeIfPresent(String.self, forKey: .command) ?? "pnpm dev"
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    public func hasSameLaunchDefinition(as other: Service) -> Bool {
        directory == other.directory && command == other.command
    }
}
