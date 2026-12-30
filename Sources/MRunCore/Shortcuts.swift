import Foundation

public enum ShortcutModifier: String, Codable, CaseIterable, Sendable, Hashable {
    case control
    case option
    case shift
    case command

    public var symbol: String {
        switch self {
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        }
    }

    public var displayName: String {
        switch self {
        case .control: return "Control"
        case .option: return "Option"
        case .shift: return "Shift"
        case .command: return "Command"
        }
    }
}

public struct KeyShortcut: Codable, Equatable, Hashable, Sendable {
    public var key: String
    public var modifiers: Set<ShortcutModifier>

    public init(key: String, modifiers: Set<ShortcutModifier> = [.command]) {
        self.key = Self.normalizeKey(key)
        self.modifiers = modifiers
    }

    private enum CodingKeys: String, CodingKey {
        case key
        case modifiers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = Self.normalizeKey(try container.decode(String.self, forKey: .key))
        let rawModifiers = try container.decodeIfPresent([ShortcutModifier].self, forKey: .modifiers) ?? []
        modifiers = Set(rawModifiers)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        let ordered = ShortcutModifier.allCases.filter { modifiers.contains($0) }
        try container.encode(ordered, forKey: .modifiers)
    }

    public static func normalizeKey(_ raw: String) -> String {
        if raw == " " { return "space" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        switch lowered {
        case "enter": return "return"
        case "esc": return "escape"
        case "backspace": return "delete"
        case "del": return "delete"
        case " ": return "space"
        case "leftarrow": return "left"
        case "rightarrow": return "right"
        case "uparrow": return "up"
        case "downarrow": return "down"
        default:
            return lowered
        }
    }

    public var isFunctionKey: Bool {
        key.hasPrefix("f") && Int(key.dropFirst()) != nil
    }

    public var hasPrimaryModifier: Bool {
        modifiers.contains(.command) || modifiers.contains(.option) || modifiers.contains(.control)
    }

    public var isValid: Bool {
        !key.isEmpty && (hasPrimaryModifier || isFunctionKey)
    }

    public var normalized: KeyShortcut {
        KeyShortcut(key: key, modifiers: modifiers)
    }

    public var displayString: String {
        let prefix = ShortcutModifier.allCases
            .filter { modifiers.contains($0) }
            .map(\.symbol)
            .joined()
        return prefix + Self.displayKey(key)
    }

    public static func displayKey(_ key: String) -> String {
        switch key {
        case "return": return "↩"
        case "tab": return "⇥"
        case "space": return "Space"
        case "delete": return "⌫"
        case "escape": return "⎋"
        case "left": return "←"
        case "right": return "→"
        case "up": return "↑"
        case "down": return "↓"
        case "pageup": return "Page Up"
        case "pagedown": return "Page Down"
        case "home": return "Home"
        case "end": return "End"
        default:
            return key.count == 1 ? key.uppercased() : key.uppercased()
        }
    }
}

public enum ShortcutAction: String, Codable, CaseIterable, Sendable {
    case startWorkspace
    case restartWorkspace
    case stopWorkspace
    case newWorkspace
    case closeWorkspace
    case previousWorkspace
    case nextWorkspace
    case openSettings
    case cycleSplitMode
    case searchTerminal
    case clearTerminal
    case copyLog
    case selectService1
    case selectService2
    case selectService3
    case selectService4
    case selectService5
    case selectService6
    case selectService7
    case selectService8
    case selectService9

    public static let primaryActions: [ShortcutAction] = [
        .startWorkspace,
        .restartWorkspace,
        .stopWorkspace,
        .newWorkspace,
        .closeWorkspace,
        .previousWorkspace,
        .nextWorkspace,
        .openSettings,
        .cycleSplitMode,
        .searchTerminal,
        .clearTerminal,
        .copyLog,
    ]

    public static let serviceActions: [ShortcutAction] = [
        .selectService1, .selectService2, .selectService3,
        .selectService4, .selectService5, .selectService6,
        .selectService7, .selectService8, .selectService9,
    ]

    public static func selectService(_ index: Int) -> ShortcutAction? {
        guard (1...9).contains(index) else { return nil }
        return serviceActions[index - 1]
    }

    public var serviceIndex: Int? {
        guard let index = Self.serviceActions.firstIndex(of: self) else { return nil }
        return index + 1
    }

    public var defaultShortcut: KeyShortcut {
        switch self {
        case .startWorkspace:
            return KeyShortcut(key: "r", modifiers: [.command])
        case .restartWorkspace:
            return KeyShortcut(key: "r", modifiers: [.command, .shift])
        case .stopWorkspace:
            return KeyShortcut(key: ".", modifiers: [.command])
        case .newWorkspace:
            return KeyShortcut(key: "n", modifiers: [.command])
        case .closeWorkspace:
            return KeyShortcut(key: "w", modifiers: [.command])
        case .previousWorkspace:
            return KeyShortcut(key: "[", modifiers: [.command, .shift])
        case .nextWorkspace:
            return KeyShortcut(key: "]", modifiers: [.command, .shift])
        case .openSettings:
            return KeyShortcut(key: ",", modifiers: [.command])
        case .cycleSplitMode:
            return KeyShortcut(key: "\\", modifiers: [.command])
        case .searchTerminal:
            return KeyShortcut(key: "f", modifiers: [.command])
        case .clearTerminal:
            return KeyShortcut(key: "k", modifiers: [.command])
        case .copyLog:
            return KeyShortcut(key: "l", modifiers: [.command, .option])
        case .selectService1, .selectService2, .selectService3,
             .selectService4, .selectService5, .selectService6,
             .selectService7, .selectService8, .selectService9:
            let index = serviceIndex ?? 1
            return KeyShortcut(key: String(index), modifiers: [.command])
        }
    }

    public var title: (zh: String, en: String) {
        switch self {
        case .startWorkspace: return ("启动当前项目", "Start Workspace")
        case .restartWorkspace: return ("重启当前项目", "Restart Workspace")
        case .stopWorkspace: return ("停止当前项目", "Stop Workspace")
        case .newWorkspace: return ("新建项目", "New Workspace")
        case .closeWorkspace: return ("关闭当前标签", "Close Tab")
        case .previousWorkspace: return ("上一个标签", "Previous Tab")
        case .nextWorkspace: return ("下一个标签", "Next Tab")
        case .openSettings: return ("设置…", "Settings…")
        case .cycleSplitMode: return ("切换分列", "Cycle Split View")
        case .searchTerminal: return ("终端内查找…", "Find in Terminal…")
        case .clearTerminal: return ("清屏", "Clear Terminal")
        case .copyLog: return ("复制当前服务日志", "Copy Service Log")
        case .selectService1, .selectService2, .selectService3,
             .selectService4, .selectService5, .selectService6,
             .selectService7, .selectService8, .selectService9:
            return ("切换到第 \(serviceIndex ?? 1) 个服务", "Select Service \(serviceIndex ?? 1)")
        }
    }

    public var category: (zh: String, en: String) {
        switch self {
        case .startWorkspace, .restartWorkspace, .stopWorkspace:
            return ("运行控制", "Run Control")
        case .newWorkspace, .closeWorkspace, .previousWorkspace, .nextWorkspace:
            return ("项目标签", "Workspace Tabs")
        case .selectService1, .selectService2, .selectService3,
             .selectService4, .selectService5, .selectService6,
             .selectService7, .selectService8, .selectService9:
            return ("服务切换", "Service Switching")
        default:
            return ("窗口与终端", "Window & Terminal")
        }
    }
}

public struct ShortcutConflict: Equatable, Sendable {
    public let shortcut: KeyShortcut
    public let actions: [ShortcutAction]

    public init(shortcut: KeyShortcut, actions: [ShortcutAction]) {
        self.shortcut = shortcut
        self.actions = actions
    }
}

public struct ShortcutBindings: Equatable, Sendable {
    public var overrides: [String: KeyShortcut]

    public init(overrides: [String: KeyShortcut] = [:]) {
        self.overrides = overrides
    }

    public func shortcut(for action: ShortcutAction) -> KeyShortcut {
        overrides[action.rawValue] ?? action.defaultShortcut
    }

    public func isCustomized(_ action: ShortcutAction) -> Bool {
        guard let override = overrides[action.rawValue] else { return false }
        return override.normalized != action.defaultShortcut.normalized
    }

    public mutating func set(_ shortcut: KeyShortcut, for action: ShortcutAction) {
        let normalized = shortcut.normalized
        if normalized == action.defaultShortcut.normalized {
            overrides.removeValue(forKey: action.rawValue)
        } else {
            overrides[action.rawValue] = normalized
        }
    }

    public mutating func reset(_ action: ShortcutAction) {
        overrides.removeValue(forKey: action.rawValue)
    }

    public mutating func resetAll() {
        overrides = [:]
    }

    public var allShortcuts: [(action: ShortcutAction, shortcut: KeyShortcut)] {
        ShortcutAction.allCases.map { ($0, shortcut(for: $0)) }
    }

    public var conflicts: [ShortcutConflict] {
        var grouped: [KeyShortcut: [ShortcutAction]] = [:]
        for action in ShortcutAction.allCases {
            let shortcut = shortcut(for: action).normalized
            guard shortcut.isValid else { continue }
            grouped[shortcut, default: []].append(action)
        }
        return grouped
            .filter { $0.value.count > 1 }
            .map { ShortcutConflict(shortcut: $0.key, actions: $0.value) }
            .sorted { $0.shortcut.displayString < $1.shortcut.displayString }
    }

    public func conflicts(for action: ShortcutAction) -> [ShortcutAction] {
        let target = shortcut(for: action).normalized
        guard target.isValid else { return [] }
        return ShortcutAction.allCases.filter { other in
            other != action && shortcut(for: other).normalized == target
        }
    }
}

public enum KeyShortcutEvent {
    public static func specialKey(forKeyCode keyCode: UInt16) -> String? {
        switch keyCode {
        case 36: return "return"
        case 48: return "tab"
        case 49: return "space"
        case 51: return "delete"
        case 53: return "escape"
        case 115: return "home"
        case 116: return "pageup"
        case 119: return "end"
        case 121: return "pagedown"
        case 123: return "left"
        case 124: return "right"
        case 125: return "down"
        case 126: return "up"
        case 122: return "f1"
        case 120: return "f2"
        case 99: return "f3"
        case 118: return "f4"
        case 96: return "f5"
        case 97: return "f6"
        case 98: return "f7"
        case 100: return "f8"
        case 101: return "f9"
        case 109: return "f10"
        case 103: return "f11"
        case 111: return "f12"
        default: return nil
        }
    }
}
