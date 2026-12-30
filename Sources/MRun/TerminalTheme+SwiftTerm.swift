import AppKit
import MRunCore
import SwiftTerm
import SwiftUI

struct TerminalPalette {
    let background: NSColor
    let foreground: NSColor
    let cursor: NSColor
    let selectionBackground: NSColor
    let selectionForeground: NSColor
    let ansi: [SwiftTerm.Color]

    init(
        background: NSColor,
        foreground: NSColor,
        cursor: NSColor,
        selectionBackground: NSColor,
        selectionForeground: NSColor,
        ansi: [SwiftTerm.Color]
    ) {
        self.background = background
        self.foreground = foreground
        self.cursor = cursor
        self.selectionBackground = selectionBackground
        self.selectionForeground = selectionForeground
        self.ansi = ansi
    }

    init(profile: TerminalProfile) {
        self.init(
            background: profile.background,
            foreground: profile.foreground,
            cursor: profile.cursor,
            selectionBackground: profile.selectionBackground,
            selectionForeground: profile.selectionForeground,
            ansi: profile.ansi.map(SwiftTerm.Color.init(nsColor:))
        )
    }

    func applying(backgroundOpacity: Double?) -> TerminalPalette {
        guard let backgroundOpacity else { return self }
        let clamped = min(max(CGFloat(backgroundOpacity), 0), 1)
        return TerminalPalette(
            background: background.withAlphaComponent(clamped),
            foreground: foreground,
            cursor: cursor,
            selectionBackground: selectionBackground,
            selectionForeground: selectionForeground,
            ansi: ansi
        )
    }
}

struct ResolvedTerminalTheme {
    let palette: TerminalPalette
    let sourceURL: URL?
}

struct TerminalThemePreviewModel {
    let background: NSColor
    let foreground: NSColor
    let ansi: [SwiftTerm.Color]
}

@MainActor
enum TerminalThemeRuntime {
    static var customThemeFile: String?

    static func invalidateTheme(path: String) {
        TerminalProfileCatalog.invalidate(path: path)
    }

    static func resolvedPalette(
        theme: TerminalTheme,
        customThemeFile: String?
    ) -> ResolvedTerminalTheme? {
        switch theme {
        case .system:
            return nil
        case .monokai:
            if let found = TerminalProfileCatalog.profile(named: "Monokai") {
                return ResolvedTerminalTheme(
                    palette: TerminalPalette(profile: found.profile),
                    sourceURL: found.url
                )
            }
            return ResolvedTerminalTheme(palette: .monokai, sourceURL: nil)
        case .matrix:
            return ResolvedTerminalTheme(palette: .matrix, sourceURL: nil)
        case .custom:
            if let path = customThemeFile, !path.isEmpty,
               let found = TerminalProfileCatalog.profile(atPath: path) {
                return ResolvedTerminalTheme(
                    palette: TerminalPalette(profile: found.profile),
                    sourceURL: found.url
                )
            }
            return ResolvedTerminalTheme(palette: .monokai, sourceURL: nil)
        }
    }

    static func previewModel(
        theme: TerminalTheme,
        customThemeFile: String?
    ) -> TerminalThemePreviewModel {
        if let palette = resolvedPalette(theme: theme, customThemeFile: customThemeFile)?.palette {
            return TerminalThemePreviewModel(
                background: palette.background,
                foreground: palette.foreground,
                ansi: palette.ansi
            )
        }
        let system = TerminalPalette.system
        return TerminalThemePreviewModel(
            background: system.background,
            foreground: system.foreground,
            ansi: system.ansi
        )
    }
}

@MainActor
private enum TerminalProfileCatalog {
    private static var cache: [String: TerminalProfile] = [:]

    static func profile(atPath path: String) -> (profile: TerminalProfile, url: URL)? {
        let expanded = NSString(string: path).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        let key = url.standardizedFileURL.path
        if let cached = cache[key] {
            return (cached, url)
        }
        guard let profile = try? TerminalProfileLoader.load(from: url) else { return nil }
        cache[key] = profile
        return (profile, url)
    }

    static func invalidate(path: String) {
        let expanded = NSString(string: path).expandingTildeInPath
        cache.removeValue(forKey: URL(fileURLWithPath: expanded).standardizedFileURL.path)
    }

    static func profile(named name: String) -> (profile: TerminalProfile, url: URL)? {
        guard let url = TerminalProfileLoader.profileURL(named: name) else { return nil }
        let path = url.standardizedFileURL.path
        if let cached = cache[path] {
            return (cached, url)
        }
        guard let profile = try? TerminalProfileLoader.load(from: url) else { return nil }
        cache[path] = profile
        return (profile, url)
    }
}

@MainActor
extension TerminalTheme {
    var displayName: String {
        switch self {
        case .system:
            return "跟随系统"
        case .monokai:
            return "Monokai"
        case .matrix:
            return "Matrix"
        case .custom:
            return "自定义"
        }
    }

    var subtitle: String {
        switch self {
        case .system:
            return "跟随 macOS"
        case .monokai:
            return "Monokai.terminal"
        case .matrix:
            return "内置 Matrix"
        case .custom:
            if let path = TerminalThemeRuntime.customThemeFile, !path.isEmpty {
                return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
                    .lastPathComponent
            }
            return "导入或编辑主题"
        }
    }

    var resolvedPalette: ResolvedTerminalTheme? {
        TerminalThemeRuntime.resolvedPalette(
            theme: self,
            customThemeFile: TerminalThemeRuntime.customThemeFile
        )
    }

    var palette: TerminalPalette? {
        resolvedPalette?.palette
    }

    var previewModel: TerminalThemePreviewModel {
        TerminalThemeRuntime.previewModel(
            theme: self,
            customThemeFile: TerminalThemeRuntime.customThemeFile
        )
    }
}

@MainActor
extension AppConfig {
    static var minimumTerminalOpacity: Double { 0.15 }

    var themeDefaultTerminalOpacity: Double {
        Double(terminalTheme.palette?.background.alphaComponent ?? 1)
    }

    var effectiveTerminalOpacity: Double {
        let raw = terminalBackgroundOpacity ?? themeDefaultTerminalOpacity
        return min(max(raw, Self.minimumTerminalOpacity), 1)
    }

    var isTerminalBackgroundTranslucent: Bool {
        effectiveTerminalOpacity < 0.999
    }

    var terminalSurfaceColor: NSColor {
        let base = terminalTheme.palette?.background ?? TerminalPalette.system.background
        return base.withAlphaComponent(CGFloat(effectiveTerminalOpacity))
    }
}

extension TerminalPalette {
    static let monokai = TerminalPalette(
        background: NSColor(hex: 0x000000, alpha: 0.75),
        foreground: NSColor(hex: 0xFFFFFF),
        cursor: NSColor(hex: 0xFFFFFF),
        selectionBackground: NSColor(hex: 0x8F9092),
        selectionForeground: NSColor(hex: 0xFFFFFF),
        ansi: [
            0x000000, 0xFF136E, 0xA2E600, 0xE6DD65,
            0x2236FD, 0xB078FF, 0x59D9F3, 0xF2F0F3,
            0xFFFFFF, 0xFF136E, 0xA2E600, 0xE6DD65,
            0x2236FD, 0xB078FF, 0x59D9F3, 0xF0F0F0,
        ].map(SwiftTerm.Color.init(hex:))
    )

    static let matrix = TerminalPalette(
        background: NSColor(hex: 0x020604),
        foreground: NSColor(hex: 0xB8FFCA),
        cursor: NSColor(hex: 0x4DFF74),
        selectionBackground: NSColor(hex: 0x173B24),
        selectionForeground: NSColor(hex: 0xE6FFED),
        ansi: [
            0x020604, 0xFF5F6D, 0x39FF88, 0xD7FF5F,
            0x38D9C9, 0x8CFF6B, 0x6DFFDA, 0xCFFFD9,
            0x31573A, 0xFF7B85, 0x67FF9E, 0xE7FF8A,
            0x5CE8DA, 0xA8FF8D, 0x90FFE3, 0xECFFEF,
        ].map(SwiftTerm.Color.init(hex:))
    )

    static var system: TerminalPalette {
        TerminalPalette(
            background: .textBackgroundColor,
            foreground: .textColor,
            cursor: .textColor,
            selectionBackground: .selectedTextBackgroundColor,
            selectionForeground: .selectedTextColor,
            ansi: SwiftTerm.Color.terminalAppColors
        )
    }
}

private extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

extension SwiftTerm.Color {
    convenience init(nsColor: NSColor) {
        let color = nsColor.usingColorSpace(.sRGB) ?? nsColor
        func channel(_ value: CGFloat) -> UInt16 {
            UInt16(round(min(max(value, 0), 1) * 65535))
        }
        self.init(
            red: channel(color.redComponent),
            green: channel(color.greenComponent),
            blue: channel(color.blueComponent)
        )
    }

    convenience init(hex: UInt32) {
        self.init(
            red8: UInt16((hex >> 16) & 0xFF),
            green8: UInt16((hex >> 8) & 0xFF),
            blue8: UInt16(hex & 0xFF)
        )
    }

    var swiftUIColor: SwiftUI.Color {
        SwiftUI.Color(
            .sRGB,
            red: Double(red) / 65535,
            green: Double(green) / 65535,
            blue: Double(blue) / 65535,
            opacity: 1
        )
    }
}
