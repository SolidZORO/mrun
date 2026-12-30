import XCTest
@testable import MRunCore

final class UpdateInstallerTests: XCTestCase {
    func testSHA256HexMatchesKnownDigest() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-sha-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertEqual(
            try UpdateInstaller.sha256Hex(of: url),
            "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        )
    }

    func testPrepareRejectsChecksumMismatch() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-update-\(UUID().uuidString).zip")
        try Data("not a real zip".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(
            try UpdateInstaller.prepare(
                zipURL: url,
                expectedSHA256: String(repeating: "0", count: 64),
                manifestVersion: "0.1.0",
                appURL: URL(fileURLWithPath: "/Applications/mrun.app"),
                expectedBundleIdentifier: "dev.mrun.desktop"
            )
        ) { error in
            XCTAssertEqual(error as? UpdateInstallError, .checksumMismatch)
        }
    }

    func testPrepareRejectsTranslocatedApp() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-update-\(UUID().uuidString).zip")
        try Data("not a real zip".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let digest = try UpdateInstaller.sha256Hex(of: url)

        XCTAssertThrowsError(
            try UpdateInstaller.prepare(
                zipURL: url,
                expectedSHA256: digest,
                manifestVersion: "0.1.0",
                appURL: URL(fileURLWithPath: "/private/var/AppTranslocation/mrun.app"),
                expectedBundleIdentifier: "dev.mrun.desktop"
            )
        ) { error in
            XCTAssertEqual(error as? UpdateInstallError, .translocated)
        }
    }

    func testPrepareExtractsAndVerifiesSignedUpdate() throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let digest = try UpdateInstaller.sha256Hex(of: fixture.zip)
        let prepared = try UpdateInstaller.prepare(
            zipURL: fixture.zip,
            expectedSHA256: digest,
            manifestVersion: "0.1.1",
            appURL: fixture.currentApp,
            expectedBundleIdentifier: "dev.mrun.desktop"
        )
        defer {
            try? FileManager.default.removeItem(at: prepared.stagingRootURL)
            try? FileManager.default.removeItem(at: prepared.scriptURL)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: prepared.stagedAppURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: prepared.scriptURL.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: prepared.scriptURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o755)
    }

    private func makeFixture() throws -> (root: URL, zip: URL, currentApp: URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-installer-\(UUID().uuidString)", isDirectory: true)
        let sourceApp = root.appendingPathComponent("source/mrun.app", isDirectory: true)
        let contents = sourceApp.appendingPathComponent("Contents", isDirectory: true)
        let macos = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)

        let executable = macos.appendingPathComponent("MRun")
        try "#!/bin/sh\nexit 0\n".write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: executable.path
        )

        let plist: [String: Any] = [
            "CFBundleIdentifier": "dev.mrun.desktop",
            "CFBundleShortVersionString": "0.1.1",
            "CFBundleExecutable": "MRun",
            "CFBundlePackageType": "APPL",
        ]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        try run("/usr/bin/codesign", ["--force", "--sign", "-", sourceApp.path])

        let zip = root.appendingPathComponent("mrun_v0.1.1_macos_arm64.zip")
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", sourceApp.path, zip.path])

        let currentApp = root.appendingPathComponent("current/mrun.app", isDirectory: true)
        try FileManager.default.createDirectory(at: currentApp, withIntermediateDirectories: true)
        return (root, zip, currentApp)
    }

    private func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(executable) \(arguments.joined(separator: " "))")
    }
}
