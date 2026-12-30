import AppKit
import Foundation
import MRunCore
import SwiftTerm
import UserNotifications

final class MRunTerminalView: LocalProcessTerminalView {
    var pasteConfirmationEnabled = false

    override func paste(_ sender: Any) {
        guard pasteConfirmationEnabled,
              let text = NSPasteboard.general.string(forType: .string),
              !text.isEmpty else {
            super.paste(sender)
            return
        }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.t("确认粘贴？", "Confirm Paste?")
        let preview = text.count > 240 ? String(text.prefix(240)) + "…" : text
        alert.informativeText = preview
        alert.addButton(withTitle: L10n.t("粘贴", "Paste"))
        alert.addButton(withTitle: L10n.t("取消", "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            super.paste(sender)
        }
    }
}

@MainActor
enum SystemNotifier {
    private static var authorizationRequested = false

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    static func requestAuthorizationIfNeeded() {
        guard !isRunningTests, !authorizationRequested else { return }
        authorizationRequested = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notify(title: String, body: String) {
        guard !isRunningTests else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

final class ForegroundNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
