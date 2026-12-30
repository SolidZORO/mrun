import AppKit
import Foundation
import MRunCore
import SwiftUI

extension Notification.Name {
    static let mrunNewWorkspace = Notification.Name("mrun.newWorkspace")
    static let mrunOpenSettings = Notification.Name("mrun.openSettings")
    static let mrunCycleSplitMode = Notification.Name("mrun.cycleSplitMode")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        TerminalRegistry.shared.terminateAllSynchronously()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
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
        WindowGroup("mrun v\(AppMetadata.currentVersion)") {
            ContentView()
                .environmentObject(model)
                .environmentObject(updates)
        }
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建项目") {
                    NotificationCenter.default.post(name: .mrunNewWorkspace, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    NotificationCenter.default.post(name: .mrunOpenSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("视图") {
                Button("切换分列") {
                    NotificationCenter.default.post(name: .mrunCycleSplitMode, object: nil)
                }
                .keyboardShortcut("\\", modifiers: .command)
            }
            CommandGroup(replacing: .appInfo) {
                Button("关于 mrun") {
                    AboutWindowController.shared.show(
                        updateController: updates,
                        colorScheme: model.config.terminalTheme == .system ? nil : .dark
                    )
                }
                Button("检查更新…") {
                    Task {
                        await updates.checkForUpdates(userInitiated: true)
                    }
                }
            }
        }
    }
}
