import XCTest
@testable import MRunCore

final class EnvironmentTests: XCTestCase {
    func testKeyValidation() {
        XCTAssertTrue(EnvironmentResolver.isValidKey("NODE_ENV"))
        XCTAssertTrue(EnvironmentResolver.isValidKey("_private1"))
        XCTAssertFalse(EnvironmentResolver.isValidKey(""))
        XCTAssertFalse(EnvironmentResolver.isValidKey("1INVALID"))
        XCTAssertFalse(EnvironmentResolver.isValidKey("BAD-KEY"))
        XCTAssertFalse(EnvironmentResolver.isValidKey("BAD=KEY"))
        XCTAssertFalse(EnvironmentResolver.isValidKey("WITH SPACE"))
    }

    func testDictionarySkipsDisabledAndInvalidEntriesAndExpandsTilde() {
        let entries = [
            EnvironmentEntry(key: "API_URL", value: "http://localhost:9955", enabled: true),
            EnvironmentEntry(key: "DISABLED", value: "nope", enabled: false),
            EnvironmentEntry(key: "1BAD", value: "nope", enabled: true),
            EnvironmentEntry(key: "CERT_PATH", value: "~/certs/dev.pem", enabled: true),
        ]

        let dictionary = EnvironmentResolver.dictionary(from: entries)

        XCTAssertEqual(dictionary["API_URL"], "http://localhost:9955")
        XCTAssertNil(dictionary["DISABLED"])
        XCTAssertNil(dictionary["1BAD"])
        XCTAssertEqual(dictionary["CERT_PATH"], NSString(string: "~/certs/dev.pem").expandingTildeInPath)
    }

    func testMergePriorityServiceOverWorkspaceOverBase() {
        let base = ["A": "base", "B": "base", "C": "base"]
        let workspace = [
            EnvironmentEntry(key: "B", value: "workspace"),
            EnvironmentEntry(key: "C", value: "workspace"),
            EnvironmentEntry(key: "D", value: "workspace"),
        ]
        let service = [
            EnvironmentEntry(key: "C", value: "service"),
            EnvironmentEntry(key: "D", value: "service"),
        ]

        let merged = EnvironmentResolver.merge(base: base, workspace: workspace, service: service)

        XCTAssertEqual(merged, [
            "A": "base",
            "B": "workspace",
            "C": "service",
            "D": "service",
        ])
    }

    func testInvalidKeysReportsOnlyEnabledEntries() {
        let entries = [
            EnvironmentEntry(key: "GOOD", value: "1", enabled: true),
            EnvironmentEntry(key: "BAD KEY", value: "2", enabled: true),
            EnvironmentEntry(key: "BAD-IGNORED", value: "3", enabled: false),
        ]

        XCTAssertEqual(EnvironmentResolver.invalidKeys(in: entries), ["BAD KEY"])
    }

    func testEntryDecodingDefaults() throws {
        let json = """
        {"key": "FOO", "value": "bar"}
        """
        let entry = try JSONDecoder().decode(EnvironmentEntry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.key, "FOO")
        XCTAssertEqual(entry.value, "bar")
        XCTAssertTrue(entry.enabled)
    }
}
