import AppKit
import Foundation
import MRunCore
import SwiftUI
import UserNotifications

extension Notification.Name {
    static let mrunNewWorkspace = Notification.Name("mrun.newWorkspace")
    static let mrunOpenSettings = Notification.Name("mrun.openSettings")
    static let mrunCycleSplitMode = Notification.Name("mrun.cycleSplitMode")
    static let mrunSearchTerminal = Notification.Name("mrun.searchTerminal")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    static var keepAliveInMenuBar = false

    private let notificationDelegate = ForegroundNotificationDelegate()

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }

    func applicationWillTerminate(_ notification: Notification) {
        TerminalRegistry.shared.terminateAllSynchronously()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !AppDelegate.keepAliveInMenuBar
    }
}

@main
enum MRunEntry {
    @MainActor
    static func main() {
        UserDefaults.standard.register(defaults: [
            "NSEnableTextInputContextBasedAutoFill": false,
            "NSAutoFillHeuristicsEnabled": false,
        ])
        MRunApp.main()
    }
}

@MainActor
struct MRunApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var updates = UpdateController()

    var body: some Scene {
        WindowGroup("mrun v\(AppMetadata.currentVersion)", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(updates)
        }
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)

        WindowGroup("mrun v\(AppMetadata.currentVersion)", id: "workspace", for: UUID.self) { $workspaceID in
            ContentView(pinnedWorkspaceID: workspaceID)
                .environmentObject(model)
                .environmentObject(updates)
        }
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)

        MenuBarExtra(
            "mrun",
            systemImage: "play.square.stack",
            isInserted: Binding(
                get: { model.config.showMenuBarIcon },
                set: { model.setShowMenuBarIcon($0) }
            )
        ) {
            MenuBarContentView()
                .environmentObject(model)
                .environmentObject(updates)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.t("新建项目", "New Workspace")) {
                    model.performShortcut(.newWorkspace)
                }
                .keyboardShortcut(for: .newWorkspace, model: model)

                Button(L10n.t("关闭当前标签", "Close Tab")) {
                    model.performShortcut(.closeWorkspace)
                }
                .keyboardShortcut(for: .closeWorkspace, model: model)
                .disabled(model.config.workspaces.count <= 1)
            }

            CommandGroup(replacing: .appSettings) {
                Button(L10n.t("设置…", "Settings…")) {
                    model.performShortcut(.openSettings)
                }
                .keyboardShortcut(for: .openSettings, model: model)
            }

            CommandMenu(L10n.t("运行", "Run")) {
                Button(L10n.t("启动当前项目", "Start Workspace")) {
                    model.performShortcut(.startWorkspace)
                }
                .keyboardShortcut(for: .startWorkspace, model: model)

                Button(L10n.t("重启当前项目", "Restart Workspace")) {
                    model.performShortcut(.restartWorkspace)
                }
                .keyboardShortcut(for: .restartWorkspace, model: model)

                Button(L10n.t("停止当前项目", "Stop Workspace")) {
                    model.performShortcut(.stopWorkspace)
                }
                .keyboardShortcut(for: .stopWorkspace, model: model)

                Divider()

                Button(L10n.t("复制当前服务日志", "Copy Service Log")) {
                    model.performShortcut(.copyLog)
                }
                .keyboardShortcut(for: .copyLog, model: model)

                Button(L10n.t("清屏", "Clear Terminal")) {
                    model.performShortcut(.clearTerminal)
                }
                .keyboardShortcut(for: .clearTerminal, model: model)

                Button(L10n.t("终端内查找…", "Find in Terminal…")) {
                    model.performShortcut(.searchTerminal)
                }
                .keyboardShortcut(for: .searchTerminal, model: model)
            }

            CommandMenu(L10n.t("标签", "Tabs")) {
                Button(L10n.t("上一个标签", "Previous Tab")) {
                    model.performShortcut(.previousWorkspace)
                }
                .keyboardShortcut(for: .previousWorkspace, model: model)

                Button(L10n.t("下一个标签", "Next Tab")) {
                    model.performShortcut(.nextWorkspace)
                }
                .keyboardShortcut(for: .nextWorkspace, model: model)

                Divider()

                ForEach(1...9, id: \.self) { index in
                    if let action = ShortcutAction.selectService(index) {
                        Button(L10n.t("切换到第 \(index) 个服务", "Select Service \(index)")) {
                            model.performShortcut(action)
                        }
                        .keyboardShortcut(for: action, model: model)
                        .disabled(serviceCount(index) == nil)
                    }
                }
            }

            CommandMenu(L10n.t("视图", "View")) {
                Button(L10n.t("切换分列", "Cycle Split View")) {
                    model.performShortcut(.cycleSplitMode)
                }
                .keyboardShortcut(for: .cycleSplitMode, model: model)

                Divider()

                Button(L10n.t("在新窗口打开当前项目", "Open Workspace in New Window")) {
                    if let workspaceID = model.selectedWorkspaceID {
                        NotificationCenter.default.post(
                            name: .mrunOpenWorkspaceWindow,
                            object: workspaceID
                        )
                    }
                }
            }

            CommandGroup(replacing: .appInfo) {
                Button(L10n.t("关于 mrun", "About mrun")) {
                    AboutWindowController.shared.show(
                        updateController: updates,
                        colorScheme: model.config.terminalTheme == .system ? nil : .dark
                    )
                }
                Button(L10n.t("检查更新…", "Check for Updates…")) {
                    Task {
                        await updates.checkForUpdates(userInitiated: true)
                    }
                }
                .disabled(updates.isBusy)
            }
        }
    }

    private func serviceCount(_ index: Int) -> Int? {
        guard let workspace = model.selectedWorkspace,
              workspace.services.indices.contains(index - 1) else {
            return nil
        }
        return index
    }
}

extension Notification.Name {
    static let mrunOpenWorkspaceWindow = Notification.Name("mrun.openWorkspaceWindow")
}

private struct MenuBarContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: UpdateController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(model.config.workspaces) { workspace in
            let running = model.runningCount(in: workspace)
            Menu {
                Button(L10n.t("启动", "Start")) {
                    model.startWorkspace(workspace.id)
                }
                Button(L10n.t("重启", "Restart")) {
                    model.restartWorkspace(workspace.id)
                }
                Button(L10n.t("停止", "Stop")) {
                    model.stopWorkspace(workspace.id)
                }
            } label: {
                Text(
                    running > 0
                        ? "\(workspace.name) · \(L10n.t("运行中", "Running")) \(running)"
                        : workspace.name
                )
            }
        }

        Divider()

        Button(L10n.t("显示主窗口", "Show Window")) {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        }

        if updates.hasPendingDownload {
            Button(L10n.t("继续下载更新", "Resume Update Download")) {
                updates.retryDownload()
            }
        } else if updates.isBusy {
            Button(L10n.t("正在检查或下载更新…", "Update in progress…")) {}
                .disabled(true)
        } else {
            Button(L10n.t("检查更新…", "Check for Updates…")) {
                Task {
                    await updates.checkForUpdates(userInitiated: true)
                }
            }
        }

        Divider()

        Button(L10n.t("退出 mrun", "Quit mrun")) {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

private extension View {
    @ViewBuilder
    func keyboardShortcut(for action: ShortcutAction, model: AppModel) -> some View {
        let shortcut = model.config.shortcuts.shortcut(for: action)
        if let keyEquivalent = shortcut.keyEquivalent,
           let modifiers = shortcut.eventModifiers {
            self.keyboardShortcut(keyEquivalent, modifiers: modifiers)
        } else {
            self
        }
    }
}

extension KeyShortcut {
    var keyEquivalent: KeyEquivalent? {
        switch key {
        case "return": return .return
        case "escape": return .escape
        case "tab": return .tab
        case "space": return .space
        case "delete": return .delete
        case "left": return .leftArrow
        case "right": return .rightArrow
        case "up": return .upArrow
        case "down": return .downArrow
        case "home": return .home
        case "end": return .end
        case "pageup": return .pageUp
        case "pagedown": return .pageDown
        default:
            if key.hasPrefix("f"), let number = Int(key.dropFirst()),
               (1...12).contains(number),
               let scalar = UnicodeScalar(0xF704 + number - 1) {
                return KeyEquivalent(Character(scalar))
            }
            guard key.count == 1, let character = key.first else { return nil }
            return KeyEquivalent(character)
        }
    }

    var eventModifiers: EventModifiers? {
        var result: EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        return result
    }
}
