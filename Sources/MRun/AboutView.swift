import AppKit
import MRunCore
import SwiftUI

struct AboutView: View {
    @EnvironmentObject private var updates: UpdateController

    var body: some View {
        VStack(spacing: 12) {
            appIcon

            VStack(spacing: 5) {
                Text("mrun")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("v\(updates.currentVersion)")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                Text("Multiple Run — 多项目终端运行器")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Link(destination: AppMetadata.githubURL) {
                Text(AppMetadata.githubURL.absoluteString)
                    .font(.system(size: 12))
            }
            .focusable(false)
            .focusEffectDisabled()

            Text(AppMetadata.copyright)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Divider()
                .frame(width: 240)
                .padding(.vertical, 2)

            updateSection
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .frame(width: 360, height: 390, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var appIcon: some View {
        let icon = NSApp.applicationIconImage ?? NSImage()
        return Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .frame(width: 68, height: 68)
    }

    @ViewBuilder
    private var updateSection: some View {
        VStack(spacing: 9) {
            updateStatus

            HStack(spacing: 8) {
                Button {
                    Task {
                        await updates.checkForUpdates(userInitiated: true)
                    }
                } label: {
                    Label("检查更新", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(updates.state == .checking)

                if case .available(let manifest) = updates.state {
                    Button("下载更新") {
                        updates.openDownload(for: manifest)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

        }
    }

    @ViewBuilder
    private var updateStatus: some View {
        switch updates.state {
        case .idle:
            Text("启动时自动检查更新")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("正在检查更新…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .upToDate:
            Text("已是最新版本")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .available(let manifest):
            VStack(spacing: 3) {
                Text("发现新版本 v\(manifest.normalizedVersion)")
                    .font(.system(size: 12, weight: .semibold))
                if let notes = manifest.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !notes.isEmpty {
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                }
            }
        case .failed(let message):
            Text("暂时无法检查更新：\(message)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
    }
}

@MainActor
final class AboutWindowController: NSObject, NSWindowDelegate {
    static let shared = AboutWindowController()

    private var window: NSWindow?
    private var hostingController: NSHostingController<AnyView>?

    func show(updateController: UpdateController, colorScheme: ColorScheme?) {
        let content = AnyView(
            AboutView()
                .environmentObject(updateController)
                .preferredColorScheme(colorScheme)
        )

        if window == nil {
            let hosting = NSHostingController(rootView: content)
            let aboutWindow = NSWindow(contentViewController: hosting)
            aboutWindow.title = "关于 mrun"
            aboutWindow.styleMask = [.titled, .closable]
            aboutWindow.isReleasedWhenClosed = false
            aboutWindow.center()
            aboutWindow.delegate = self
            hostingController = hosting
            window = aboutWindow
        } else {
            hostingController?.rootView = content
        }

        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak self] in
            self?.window?.makeFirstResponder(nil)
        }
    }
}
