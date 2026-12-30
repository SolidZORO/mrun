import AppKit
import Foundation

struct TerminalProfile: Equatable {
    let name: String
    let background: NSColor
    let foreground: NSColor
    let cursor: NSColor
    let selectionBackground: NSColor
    let selectionForeground: NSColor
    let ansi: [NSColor]
}

enum TerminalProfileError: LocalizedError, Equatable {
    case invalidFormat
    case missingColor(String)
    case unsupportedColor(String)

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return "不是有效的 Terminal 主题文件"
        case .missingColor(let key):
            return "缺少颜色项：\(key)"
        case .unsupportedColor(let key):
            return "无法解析颜色：\(key)"
        }
    }
}

enum TerminalProfileLoader {
    private static let ansiKeys = [
        "ANSIBlackColor",
        "ANSIRedColor",
        "ANSIGreenColor",
        "ANSIYellowColor",
        "ANSIBlueColor",
        "ANSIMagentaColor",
        "ANSICyanColor",
        "ANSIWhiteColor",
        "ANSIBrightBlackColor",
        "ANSIBrightRedColor",
        "ANSIBrightGreenColor",
        "ANSIBrightYellowColor",
        "ANSIBrightBlueColor",
        "ANSIBrightMagentaColor",
        "ANSIBrightCyanColor",
        "ANSIBrightWhiteColor",
    ]

    static func searchDirectories(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        resourceURL: URL? = Bundle.main.resourceURL
    ) -> [URL] {
        var directories: [URL] = []

        if let override = environment["MRUN_THEMES_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            let expanded = NSString(string: override).expandingTildeInPath
            directories.append(URL(fileURLWithPath: expanded, isDirectory: true))
        }

        directories.append(
            homeDirectory
                .appendingPathComponent(".config", isDirectory: true)
                .appendingPathComponent("mrun", isDirectory: true)
                .appendingPathComponent("themes", isDirectory: true)
        )

        if let resourceURL {
            directories.append(resourceURL.appendingPathComponent("Themes", isDirectory: true))
        }

        return directories
    }

    static func profileURL(named name: String, directories: [URL]? = nil) -> URL? {
        let fileName = name.hasSuffix(".terminal") ? name : "\(name).terminal"
        for directory in directories ?? searchDirectories() {
            let url = directory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    static func load(from url: URL) throws -> TerminalProfile {
        let data = try Data(contentsOf: url)
        return try parse(data: data, fallbackName: url.deletingPathExtension().lastPathComponent)
    }

    static func parse(data: Data, fallbackName: String = "Terminal") throws -> TerminalProfile {
        let propertyList: Any
        do {
            propertyList = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            throw TerminalProfileError.invalidFormat
        }
        guard let plist = propertyList as? [String: Any] else {
            throw TerminalProfileError.invalidFormat
        }

        if plist["Background Color"] != nil {
            return try parseITermColors(plist: plist, fallbackName: fallbackName)
        }

        let rawName = (plist["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (rawName?.isEmpty == false) ? rawName! : fallbackName
        let background = try color(in: plist, key: "BackgroundColor")
        let foreground = try color(in: plist, key: "TextColor", alternatives: ["ForegroundColor"])
        let cursor = try optionalColor(in: plist, key: "CursorColor") ?? foreground
        let selectionBackground = try optionalColor(in: plist, key: "SelectionColor")
            ?? NSColor(srgbRed: 0.56, green: 0.57, blue: 0.58, alpha: 1)
        let ansi = try ansiKeys.map { try color(in: plist, key: $0) }

        return TerminalProfile(
            name: name,
            background: background,
            foreground: foreground,
            cursor: cursor,
            selectionBackground: selectionBackground,
            selectionForeground: foreground,
            ansi: ansi
        )
    }

    private static let itermAnsiKeys = [
        "Ansi 0 Color",
        "Ansi 1 Color",
        "Ansi 2 Color",
        "Ansi 3 Color",
        "Ansi 4 Color",
        "Ansi 5 Color",
        "Ansi 6 Color",
        "Ansi 7 Color",
        "Ansi 8 Color",
        "Ansi 9 Color",
        "Ansi 10 Color",
        "Ansi 11 Color",
        "Ansi 12 Color",
        "Ansi 13 Color",
        "Ansi 14 Color",
        "Ansi 15 Color",
    ]

    private static func parseITermColors(
        plist: [String: Any],
        fallbackName: String
    ) throws -> TerminalProfile {
        let rawName = (plist["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (rawName?.isEmpty == false) ? rawName! : fallbackName
        let background = try itermColor(in: plist, key: "Background Color")
        let foreground = try itermColor(in: plist, key: "Foreground Color")
        let cursor = try optionalItermColor(in: plist, key: "Cursor Color") ?? foreground
        let selectionBackground = try optionalItermColor(in: plist, key: "Selection Color")
            ?? NSColor(srgbRed: 0.56, green: 0.57, blue: 0.58, alpha: 1)
        let ansi = try itermAnsiKeys.map { try itermColor(in: plist, key: $0) }
        return TerminalProfile(
            name: name,
            background: background,
            foreground: foreground,
            cursor: cursor,
            selectionBackground: selectionBackground,
            selectionForeground: foreground,
            ansi: ansi
        )
    }

    private static func itermColor(in plist: [String: Any], key: String) throws -> NSColor {
        guard let color = try optionalItermColor(in: plist, key: key) else {
            throw TerminalProfileError.missingColor(key)
        }
        return color
    }

    private static func optionalItermColor(in plist: [String: Any], key: String) throws -> NSColor? {
        guard let dict = plist[key] as? [String: Any] else { return nil }
        guard let red = (dict["Red Component"] as? NSNumber)?.doubleValue,
              let green = (dict["Green Component"] as? NSNumber)?.doubleValue,
              let blue = (dict["Blue Component"] as? NSNumber)?.doubleValue else {
            throw TerminalProfileError.unsupportedColor(key)
        }
        let alpha = (dict["Alpha Component"] as? NSNumber)?.doubleValue ?? 1
        return NSColor(
            srgbRed: CGFloat(min(max(red, 0), 1)),
            green: CGFloat(min(max(green, 0), 1)),
            blue: CGFloat(min(max(blue, 0), 1)),
            alpha: CGFloat(min(max(alpha, 0), 1))
        )
    }

    static func encodeITermColors(_ profile: TerminalProfile) throws -> Data {
        func components(_ color: NSColor) -> [String: Any] {
            let srgb = color.usingColorSpace(.sRGB) ?? color
            return [
                "Red Component": Double(srgb.redComponent),
                "Green Component": Double(srgb.greenComponent),
                "Blue Component": Double(srgb.blueComponent),
                "Alpha Component": Double(srgb.alphaComponent),
                "Color Space": "sRGB",
            ]
        }

        var plist: [String: Any] = [
            "Background Color": components(profile.background),
            "Foreground Color": components(profile.foreground),
            "Cursor Color": components(profile.cursor),
            "Selection Color": components(profile.selectionBackground),
        ]
        for (index, key) in itermAnsiKeys.enumerated() where index < profile.ansi.count {
            plist[key] = components(profile.ansi[index])
        }
        return try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
    }

    static func customThemesDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("mrun", isDirectory: true)
            .appendingPathComponent("themes", isDirectory: true)
    }

    private static func color(
        in plist: [String: Any],
        key: String,
        alternatives: [String] = []
    ) throws -> NSColor {
        if let value = try optionalColor(in: plist, key: key) {
            return value
        }
        for alternative in alternatives {
            if let value = try optionalColor(in: plist, key: alternative) {
                return value
            }
        }
        throw TerminalProfileError.missingColor(key)
    }

    private static func optionalColor(in plist: [String: Any], key: String) throws -> NSColor? {
        guard let data = plist[key] as? Data else { return nil }
        let archived: NSColor?
        do {
            archived = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data)
        } catch {
            throw TerminalProfileError.unsupportedColor(key)
        }
        guard let color = archived?.usingColorSpace(.sRGB) else {
            throw TerminalProfileError.unsupportedColor(key)
        }
        return color
    }
}
