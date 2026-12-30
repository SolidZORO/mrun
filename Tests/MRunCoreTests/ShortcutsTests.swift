import XCTest
@testable import MRunCore

final class ShortcutsTests: XCTestCase {
    func testDefaultShortcutsMatchDocumentedBindings() {
        let bindings = ShortcutBindings()

        XCTAssertEqual(bindings.shortcut(for: .startWorkspace).displayString, "⌘R")
        XCTAssertEqual(bindings.shortcut(for: .restartWorkspace).displayString, "⇧⌘R")
        XCTAssertEqual(bindings.shortcut(for: .stopWorkspace).displayString, "⌘.")
        XCTAssertEqual(bindings.shortcut(for: .newWorkspace).displayString, "⌘N")
        XCTAssertEqual(bindings.shortcut(for: .closeWorkspace).displayString, "⌘W")
        XCTAssertEqual(bindings.shortcut(for: .previousWorkspace).displayString, "⇧⌘[")
        XCTAssertEqual(bindings.shortcut(for: .nextWorkspace).displayString, "⇧⌘]")
        XCTAssertEqual(bindings.shortcut(for: .openSettings).displayString, "⌘,")
        XCTAssertEqual(bindings.shortcut(for: .cycleSplitMode).displayString, "⌘\\")
        XCTAssertEqual(bindings.shortcut(for: .searchTerminal).displayString, "⌘F")
        XCTAssertEqual(bindings.shortcut(for: .clearTerminal).displayString, "⌘K")
        XCTAssertEqual(bindings.shortcut(for: .copyLog).displayString, "⌥⌘L")
        XCTAssertEqual(bindings.shortcut(for: .selectService1).displayString, "⌘1")
        XCTAssertEqual(bindings.shortcut(for: .selectService9).displayString, "⌘9")
        XCTAssertTrue(bindings.conflicts.isEmpty)
    }

    func testSetResetAndResetAll() {
        var bindings = ShortcutBindings()
        let custom = KeyShortcut(key: "T", modifiers: [.command, .option])

        bindings.set(custom, for: .newWorkspace)
        XCTAssertTrue(bindings.isCustomized(.newWorkspace))
        XCTAssertEqual(bindings.shortcut(for: .newWorkspace), KeyShortcut(key: "t", modifiers: [.command, .option]))

        bindings.reset(.newWorkspace)
        XCTAssertFalse(bindings.isCustomized(.newWorkspace))
        XCTAssertEqual(bindings.shortcut(for: .newWorkspace), .init(key: "n", modifiers: [.command]))

        bindings.set(custom, for: .newWorkspace)
        bindings.set(custom, for: .openSettings)
        XCTAssertEqual(bindings.conflicts.count, 1)
        XCTAssertEqual(Set(bindings.conflicts[0].actions), [.newWorkspace, .openSettings])

        bindings.resetAll()
        XCTAssertTrue(bindings.overrides.isEmpty)
        XCTAssertTrue(bindings.conflicts.isEmpty)
    }

    func testSettingDefaultValueRemovesOverride() {
        var bindings = ShortcutBindings()
        bindings.set(KeyShortcut(key: "t", modifiers: [.command]), for: .newWorkspace)
        XCTAssertTrue(bindings.isCustomized(.newWorkspace))

        bindings.set(ShortcutAction.newWorkspace.defaultShortcut, for: .newWorkspace)
        XCTAssertNil(bindings.overrides[ShortcutAction.newWorkspace.rawValue])
        XCTAssertFalse(bindings.isCustomized(.newWorkspace))
    }

    func testConflictLookupIgnoresInvalidShortcuts() {
        var bindings = ShortcutBindings()
        let invalid = KeyShortcut(key: "x", modifiers: [])
        bindings.set(invalid, for: .newWorkspace)
        bindings.set(invalid, for: .openSettings)

        XCTAssertTrue(bindings.conflicts.isEmpty)
        XCTAssertTrue(bindings.conflicts(for: .newWorkspace).isEmpty)
    }

    func testShortcutValidationAndNormalization() {
        XCTAssertFalse(KeyShortcut(key: "a", modifiers: []).isValid)
        XCTAssertTrue(KeyShortcut(key: "a", modifiers: [.command]).isValid)
        XCTAssertTrue(KeyShortcut(key: "f5", modifiers: []).isValid)
        XCTAssertTrue(KeyShortcut(key: "F12", modifiers: []).isValid)

        XCTAssertEqual(KeyShortcut.normalizeKey("Enter"), "return")
        XCTAssertEqual(KeyShortcut.normalizeKey(" "), "space")
        XCTAssertEqual(KeyShortcut.normalizeKey("LeftArrow"), "left")
        XCTAssertEqual(KeyShortcut.displayKey("return"), "↩")
        XCTAssertEqual(KeyShortcut.displayKey("space"), "Space")
        XCTAssertEqual(KeyShortcut.displayKey("a"), "A")
    }

    func testShortcutCodableRoundTrip() throws {
        let shortcut = KeyShortcut(key: "R", modifiers: [.command, .shift, .option])
        let data = try JSONEncoder().encode(shortcut)
        let decoded = try JSONDecoder().decode(KeyShortcut.self, from: data)

        XCTAssertEqual(decoded, KeyShortcut(key: "r", modifiers: [.command, .shift, .option]))
        XCTAssertEqual(decoded.displayString, "⌥⇧⌘R")
    }

    func testSpecialKeyMapping() {
        XCTAssertEqual(KeyShortcutEvent.specialKey(forKeyCode: 36), "return")
        XCTAssertEqual(KeyShortcutEvent.specialKey(forKeyCode: 53), "escape")
        XCTAssertEqual(KeyShortcutEvent.specialKey(forKeyCode: 123), "left")
        XCTAssertEqual(KeyShortcutEvent.specialKey(forKeyCode: 111), "f12")
        XCTAssertNil(KeyShortcutEvent.specialKey(forKeyCode: 0))
    }
}
