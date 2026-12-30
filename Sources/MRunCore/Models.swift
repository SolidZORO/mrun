import Foundation

public enum TerminalTheme: String, Codable, CaseIterable, Sendable {
    case system
    case monokai
    case matrix
    case custom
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
    public static let minimumTerminalFontSize = 5
    public static let maximumTerminalFontSize = 20
    public static let defaultTerminalLineHeight = 1.0
    public static let minimumTerminalLineHeight = 0.8
    public static let maximumTerminalLineHeight = 2.0
    public static let defaultTerminalLetterSpacing = 0.0
    public static let minimumTerminalLetterSpacing = -1.0
    public static let maximumTerminalLetterSpacing = 4.0
    public static let defaultCPUAlertThreshold = 90.0
    public static let minimumCPUAlertThreshold = 10.0
    public static let maximumCPUAlertThreshold = 200.0
    public static let defaultMemoryAlertThresholdMB = 2048.0
    public static let minimumMemoryAlertThresholdMB = 128.0
    public static let maximumMemoryAlertThresholdMB = 32768.0

    public var version: Int
    public var selectedWorkspaceID: UUID?
    public var selectedServiceByWorkspace: [String: UUID]
    public var terminalTheme: TerminalTheme
    public var customThemeFile: String?
    public var terminalBackgroundOpacity: Double?
    public var terminalFontSize: Int
    public var terminalFontFamily: String?
    public var terminalLineHeight: Double
    public var terminalLetterSpacing: Double
    public var terminalLigatures: Bool
    public var copyOnSelect: Bool
    public var pasteConfirmation: Bool
    public var terminalLoggingEnabled: Bool
    public var splitMode: SplitMode
    public var autoUpdate: Bool
    public var autoStartOnLaunch: Bool
    public var autoOpenBrowserOnPort: Bool
    public var notifyOnCrash: Bool
    public var resourceAlertsEnabled: Bool
    public var cpuAlertThreshold: Double
    public var memoryAlertThresholdMB: Double
    public var showMenuBarIcon: Bool
    public var language: AppLanguage
    public var shortcutOverrides: [String: KeyShortcut]
    public var workspaces: [Workspace]

    public init(
        version: Int = 1,
        selectedWorkspaceID: UUID? = nil,
        selectedServiceByWorkspace: [String: UUID] = [:],
        terminalTheme: TerminalTheme = .monokai,
        customThemeFile: String? = nil,
        terminalBackgroundOpacity: Double? = nil,
        terminalFontSize: Int = AppConfig.defaultTerminalFontSize,
        terminalFontFamily: String? = nil,
        terminalLineHeight: Double = AppConfig.defaultTerminalLineHeight,
        terminalLetterSpacing: Double = AppConfig.defaultTerminalLetterSpacing,
        terminalLigatures: Bool = true,
        copyOnSelect: Bool = false,
        pasteConfirmation: Bool = false,
        terminalLoggingEnabled: Bool = false,
        splitMode: SplitMode = .off,
        autoUpdate: Bool = true,
        autoStartOnLaunch: Bool = false,
        autoOpenBrowserOnPort: Bool = false,
        notifyOnCrash: Bool = true,
        resourceAlertsEnabled: Bool = true,
        cpuAlertThreshold: Double = AppConfig.defaultCPUAlertThreshold,
        memoryAlertThresholdMB: Double = AppConfig.defaultMemoryAlertThresholdMB,
        showMenuBarIcon: Bool = false,
        language: AppLanguage = .zhHans,
        shortcutOverrides: [String: KeyShortcut] = [:],
        workspaces: [Workspace] = []
    ) {
        self.version = version
        self.selectedWorkspaceID = selectedWorkspaceID
        self.selectedServiceByWorkspace = selectedServiceByWorkspace
        self.terminalTheme = terminalTheme
        self.customThemeFile = customThemeFile
        self.terminalBackgroundOpacity = terminalBackgroundOpacity
        self.terminalFontSize = terminalFontSize
        self.terminalFontFamily = terminalFontFamily
        self.terminalLineHeight = terminalLineHeight
        self.terminalLetterSpacing = terminalLetterSpacing
        self.terminalLigatures = terminalLigatures
        self.copyOnSelect = copyOnSelect
        self.pasteConfirmation = pasteConfirmation
        self.terminalLoggingEnabled = terminalLoggingEnabled
        self.splitMode = splitMode
        self.autoUpdate = autoUpdate
        self.autoStartOnLaunch = autoStartOnLaunch
        self.autoOpenBrowserOnPort = autoOpenBrowserOnPort
        self.notifyOnCrash = notifyOnCrash
        self.resourceAlertsEnabled = resourceAlertsEnabled
        self.cpuAlertThreshold = cpuAlertThreshold
        self.memoryAlertThresholdMB = memoryAlertThresholdMB
        self.showMenuBarIcon = showMenuBarIcon
        self.language = language
        self.shortcutOverrides = shortcutOverrides
        self.workspaces = workspaces
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case selectedWorkspaceID
        case selectedServiceByWorkspace
        case terminalTheme
        case customThemeFile
        case terminalBackgroundOpacity
        case terminalFontSize
        case terminalFontFamily
        case terminalLineHeight
        case terminalLetterSpacing
        case terminalLigatures
        case copyOnSelect
        case pasteConfirmation
        case terminalLoggingEnabled
        case splitMode
        case autoUpdate
        case autoStartOnLaunch
        case autoOpenBrowserOnPort
        case notifyOnCrash
        case resourceAlertsEnabled
        case cpuAlertThreshold
        case memoryAlertThresholdMB
        case showMenuBarIcon
        case language
        case shortcutOverrides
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
        customThemeFile = try container.decodeIfPresent(String.self, forKey: .customThemeFile)
        terminalBackgroundOpacity = try container.decodeIfPresent(
            Double.self,
            forKey: .terminalBackgroundOpacity
        )
        terminalFontSize = try container.decodeIfPresent(
            Int.self,
            forKey: .terminalFontSize
        ) ?? Self.defaultTerminalFontSize
        terminalFontFamily = try container.decodeIfPresent(String.self, forKey: .terminalFontFamily)
        terminalLineHeight = try container.decodeIfPresent(
            Double.self,
            forKey: .terminalLineHeight
        ) ?? Self.defaultTerminalLineHeight
        terminalLetterSpacing = try container.decodeIfPresent(
            Double.self,
            forKey: .terminalLetterSpacing
        ) ?? Self.defaultTerminalLetterSpacing
        terminalLigatures = try container.decodeIfPresent(
            Bool.self,
            forKey: .terminalLigatures
        ) ?? true
        copyOnSelect = try container.decodeIfPresent(Bool.self, forKey: .copyOnSelect) ?? false
        pasteConfirmation = try container.decodeIfPresent(Bool.self, forKey: .pasteConfirmation) ?? false
        terminalLoggingEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .terminalLoggingEnabled
        ) ?? false
        splitMode = try container.decodeIfPresent(
            SplitMode.self,
            forKey: .splitMode
        ) ?? .off
        autoUpdate = try container.decodeIfPresent(
            Bool.self,
            forKey: .autoUpdate
        ) ?? true
        autoStartOnLaunch = try container.decodeIfPresent(
            Bool.self,
            forKey: .autoStartOnLaunch
        ) ?? false
        autoOpenBrowserOnPort = try container.decodeIfPresent(
            Bool.self,
            forKey: .autoOpenBrowserOnPort
        ) ?? false
        notifyOnCrash = try container.decodeIfPresent(
            Bool.self,
            forKey: .notifyOnCrash
        ) ?? true
        resourceAlertsEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .resourceAlertsEnabled
        ) ?? true
        cpuAlertThreshold = try container.decodeIfPresent(
            Double.self,
            forKey: .cpuAlertThreshold
        ) ?? Self.defaultCPUAlertThreshold
        memoryAlertThresholdMB = try container.decodeIfPresent(
            Double.self,
            forKey: .memoryAlertThresholdMB
        ) ?? Self.defaultMemoryAlertThresholdMB
        showMenuBarIcon = try container.decodeIfPresent(
            Bool.self,
            forKey: .showMenuBarIcon
        ) ?? false
        language = try container.decodeIfPresent(
            AppLanguage.self,
            forKey: .language
        ) ?? .zhHans
        shortcutOverrides = try container.decodeIfPresent(
            [String: KeyShortcut].self,
            forKey: .shortcutOverrides
        ) ?? [:]
        workspaces = try container.decode([Workspace].self, forKey: .workspaces)
    }

    public var effectiveTerminalFontSize: Int {
        min(
            max(terminalFontSize, Self.minimumTerminalFontSize),
            Self.maximumTerminalFontSize
        )
    }

    public var effectiveTerminalLineHeight: Double {
        min(
            max(terminalLineHeight, Self.minimumTerminalLineHeight),
            Self.maximumTerminalLineHeight
        )
    }

    public var effectiveTerminalLetterSpacing: Double {
        min(
            max(terminalLetterSpacing, Self.minimumTerminalLetterSpacing),
            Self.maximumTerminalLetterSpacing
        )
    }

    public var effectiveCPUAlertThreshold: Double {
        min(
            max(cpuAlertThreshold, Self.minimumCPUAlertThreshold),
            Self.maximumCPUAlertThreshold
        )
    }

    public var effectiveMemoryAlertThresholdMB: Double {
        min(
            max(memoryAlertThresholdMB, Self.minimumMemoryAlertThresholdMB),
            Self.maximumMemoryAlertThresholdMB
        )
    }

    public var shortcuts: ShortcutBindings {
        get { ShortcutBindings(overrides: shortcutOverrides) }
        set { shortcutOverrides = newValue.overrides }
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
    public var defaultCommand: String
    public var environment: [EnvironmentEntry]
    public var services: [Service]

    public init(
        id: UUID = UUID(),
        name: String,
        defaultCommand: String = "pnpm dev",
        environment: [EnvironmentEntry] = [],
        services: [Service]
    ) {
        self.id = id
        self.name = name
        self.defaultCommand = defaultCommand
        self.environment = environment
        self.services = services
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case defaultCommand
        case environment
        case services
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        defaultCommand = try container.decodeIfPresent(String.self, forKey: .defaultCommand) ?? "pnpm dev"
        environment = try container.decodeIfPresent([EnvironmentEntry].self, forKey: .environment) ?? []
        services = try container.decode([Service].self, forKey: .services)
    }

    public func effectiveCommand(for service: Service) -> String {
        let command = service.command.trimmingCharacters(in: .whitespacesAndNewlines)
        if !command.isEmpty {
            return command
        }
        let fallback = defaultCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? "pnpm dev" : fallback
    }

    public func duplicate(nameSuffix: String) -> Workspace {
        Workspace(
            id: UUID(),
            name: "\(name) \(nameSuffix)",
            defaultCommand: defaultCommand,
            environment: environment.map {
                EnvironmentEntry(id: UUID(), key: $0.key, value: $0.value, enabled: $0.enabled)
            },
            services: services.map { service in
                Service(
                    id: UUID(),
                    name: service.name,
                    directory: service.directory,
                    command: service.command,
                    enabled: service.enabled,
                    environment: service.environment.map {
                        EnvironmentEntry(id: UUID(), key: $0.key, value: $0.value, enabled: $0.enabled)
                    }
                )
            }
        )
    }
}

public struct Service: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var directory: String
    public var command: String
    public var enabled: Bool
    public var environment: [EnvironmentEntry]

    public init(
        id: UUID = UUID(),
        name: String,
        directory: String,
        command: String = "pnpm dev",
        enabled: Bool = true,
        environment: [EnvironmentEntry] = []
    ) {
        self.id = id
        self.name = name
        self.directory = directory
        self.command = command
        self.enabled = enabled
        self.environment = environment
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case directory
        case command
        case enabled
        case environment
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        directory = try container.decode(String.self, forKey: .directory)
        command = try container.decodeIfPresent(String.self, forKey: .command) ?? "pnpm dev"
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        environment = try container.decodeIfPresent([EnvironmentEntry].self, forKey: .environment) ?? []
    }

    public func hasSameLaunchDefinition(as other: Service) -> Bool {
        directory == other.directory
            && command == other.command
            && environment == other.environment
    }
}
