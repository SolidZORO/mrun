import AppKit
import XCTest
@testable import MRun
@testable import MRunCore

final class TerminalProfileTests: XCTestCase {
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

    func testParseBuildsPaletteFromTerminalPlist() throws {
        var plist: [String: Any] = ["name": "Probe"]
        plist["BackgroundColor"] = try archive(NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.75))
        plist["TextColor"] = try archive(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        plist["CursorColor"] = try archive(NSColor(srgbRed: 1, green: 0.5, blue: 0.25, alpha: 1))
        plist["SelectionColor"] = try archive(NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))

        for (index, key) in Self.ansiKeys.enumerated() {
            let value = CGFloat(index + 1) / 16
            plist[key] = try archive(NSColor(srgbRed: value, green: value, blue: value, alpha: 1))
        }

        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        let profile = try TerminalProfileLoader.parse(data: data)

        XCTAssertEqual(profile.name, "Probe")
        assertColor(profile.background, red: 0, green: 0, blue: 0, alpha: 0.75)
        assertColor(profile.foreground, red: 1, green: 1, blue: 1)
        assertColor(profile.cursor, red: 1, green: 0.5, blue: 0.25)
        assertColor(profile.selectionBackground, red: 0.5, green: 0.5, blue: 0.5)
        XCTAssertEqual(profile.ansi.count, 16)
        assertColor(profile.ansi[0], red: 1.0 / 16, green: 1.0 / 16, blue: 1.0 / 16)
        assertColor(profile.ansi[15], red: 1, green: 1, blue: 1)
    }

    func testParseRejectsInvalidData() {
        XCTAssertThrowsError(try TerminalProfileLoader.parse(data: Data("not-a-plist".utf8))) { error in
            XCTAssertEqual(error as? TerminalProfileError, .invalidFormat)
        }
    }

    func testParseITermColorsAndEncodeRoundTrip() throws {
        func color(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> [String: Any] {
            [
                "Red Component": red,
                "Green Component": green,
                "Blue Component": blue,
                "Alpha Component": alpha,
                "Color Space": "sRGB",
            ]
        }

        var plist: [String: Any] = [
            "Background Color": color(0.1, 0.2, 0.3, 0.8),
            "Foreground Color": color(0.9, 0.9, 0.9),
            "Cursor Color": color(0.2, 0.9, 0.4),
            "Selection Color": color(0.4, 0.5, 0.6),
        ]
        let ansiNames = [
            "Ansi 0 Color", "Ansi 1 Color", "Ansi 2 Color", "Ansi 3 Color",
            "Ansi 4 Color", "Ansi 5 Color", "Ansi 6 Color", "Ansi 7 Color",
            "Ansi 8 Color", "Ansi 9 Color", "Ansi 10 Color", "Ansi 11 Color",
            "Ansi 12 Color", "Ansi 13 Color", "Ansi 14 Color", "Ansi 15 Color",
        ]
        for (index, key) in ansiNames.enumerated() {
            let value = Double(index) / 15
            plist[key] = color(value, value, value)
        }
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )

        let profile = try TerminalProfileLoader.parse(data: data, fallbackName: "Imported")
        XCTAssertEqual(profile.name, "Imported")
        assertColor(profile.background, red: 0.1, green: 0.2, blue: 0.3, alpha: 0.8)
        assertColor(profile.foreground, red: 0.9, green: 0.9, blue: 0.9)
        assertColor(profile.cursor, red: 0.2, green: 0.9, blue: 0.4)
        assertColor(profile.ansi[0], red: 0, green: 0, blue: 0)
        assertColor(profile.ansi[15], red: 1, green: 1, blue: 1)

        let encoded = try TerminalProfileLoader.encodeITermColors(profile)
        let reparsed = try TerminalProfileLoader.parse(data: encoded, fallbackName: "Encoded")
        XCTAssertEqual(reparsed.name, "Encoded")
        assertColor(reparsed.background, red: 0.1, green: 0.2, blue: 0.3, alpha: 0.8)
        assertColor(reparsed.foreground, red: 0.9, green: 0.9, blue: 0.9)
        assertColor(reparsed.ansi[7], red: 7.0 / 15, green: 7.0 / 15, blue: 7.0 / 15)
    }

    func testUserMonokaiTerminalProfile() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = repositoryRoot.appendingPathComponent("themes/Monokai.terminal")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: url.path),
            "themes/Monokai.terminal 不在仓库中"
        )

        let profile = try TerminalProfileLoader.load(from: url)

        XCTAssertEqual(profile.name, "Monokai")
        assertColor(profile.background, red: 0, green: 0, blue: 0, alpha: 0.75)
        assertColor(profile.foreground, red: 1, green: 1, blue: 1)
        assertColor(profile.cursor, red: 1, green: 1, blue: 1)
        assertColor(profile.ansi[0], red: 0, green: 0, blue: 0)
        assertColor(profile.ansi[1], red: 0xFF / 255, green: 0x13 / 255, blue: 0x6E / 255)
        assertColor(profile.ansi[2], red: 0xA2 / 255, green: 0xE6 / 255, blue: 0)
        assertColor(profile.ansi[3], red: 0xE6 / 255, green: 0xDD / 255, blue: 0x65 / 255)
        assertColor(profile.ansi[4], red: 0x22 / 255, green: 0x36 / 255, blue: 0xFD / 255)
        assertColor(profile.ansi[5], red: 0xB0 / 255, green: 0x78 / 255, blue: 0xFF / 255)
        assertColor(profile.ansi[6], red: 0x59 / 255, green: 0xD9 / 255, blue: 0xF3 / 255)
        assertColor(profile.ansi[7], red: 0xF2 / 255, green: 0xF0 / 255, blue: 0xF3 / 255)
        assertColor(profile.ansi[8], red: 1, green: 1, blue: 1)
        assertColor(profile.ansi[15], red: 0xF0 / 255, green: 0xF0 / 255, blue: 0xF0 / 255)
    }

    func testThemeSearchDirectoriesPreferEnvironmentThenUserConfig() {
        let directories = TerminalProfileLoader.searchDirectories(
            environment: ["MRUN_THEMES_DIR": "/tmp/mrun-themes"],
            homeDirectory: URL(fileURLWithPath: "/Users/tester"),
            resourceURL: URL(fileURLWithPath: "/Applications/mrun.app/Contents/Resources")
        )

        XCTAssertEqual(
            directories.map(\.path),
            [
                "/tmp/mrun-themes",
                "/Users/tester/.config/mrun/themes",
                "/Applications/mrun.app/Contents/Resources/Themes",
            ]
        )
    }

    @MainActor
    func testBackgroundOpacityOverrideAndClamp() {
        var config = AppConfig(terminalTheme: .monokai)
        XCTAssertEqual(config.effectiveTerminalOpacity, 0.75, accuracy: 0.01)
        XCTAssertTrue(config.isTerminalBackgroundTranslucent)

        config.terminalBackgroundOpacity = 0.4
        XCTAssertEqual(config.effectiveTerminalOpacity, 0.4, accuracy: 0.001)

        config.terminalBackgroundOpacity = 0.01
        XCTAssertEqual(
            config.effectiveTerminalOpacity,
            AppConfig.minimumTerminalOpacity,
            accuracy: 0.001
        )

        config.terminalTheme = .system
        config.terminalBackgroundOpacity = nil
        XCTAssertEqual(config.effectiveTerminalOpacity, 1, accuracy: 0.001)
        XCTAssertFalse(config.isTerminalBackgroundTranslucent)
    }

    private func archive(_ color: NSColor) throws -> Data {
        try NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)
    }

    private func assertColor(
        _ color: NSColor,
        red: CGFloat,
        green: CGFloat,
        blue: CGFloat,
        alpha: CGFloat = 1,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let srgb = color.usingColorSpace(.sRGB) else {
            XCTFail("无法转换为 sRGB", file: file, line: line)
            return
        }
        XCTAssertEqual(srgb.redComponent, red, accuracy: 1.0 / 255.0, file: file, line: line)
        XCTAssertEqual(srgb.greenComponent, green, accuracy: 1.0 / 255.0, file: file, line: line)
        XCTAssertEqual(srgb.blueComponent, blue, accuracy: 1.0 / 255.0, file: file, line: line)
        XCTAssertEqual(srgb.alphaComponent, alpha, accuracy: 0.01, file: file, line: line)
    }
}
