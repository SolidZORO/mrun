import XCTest
@testable import MRunCore

final class PackageJSONInspectorTests: XCTestCase {
    func testScriptsAreSortedWithRunScriptsFirst() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        try writePackageJSON(
            to: directory,
            object: [
                "scripts": [
                    "test": "vitest",
                    "build": "vite build",
                    "serve": "vite preview",
                    "dev:ssl": "vite --https",
                    "dev": "vite",
                    "start": "node server.js",
                ],
            ]
        )

        let scripts = try XCTUnwrap(PackageJSONInspector.scripts(inDirectory: directory.path))
        XCTAssertEqual(
            scripts.map(\.name),
            ["dev", "dev:ssl", "start", "serve", "build", "test"]
        )
        XCTAssertEqual(
            PackageJSONInspector.preferredSelection(scripts),
            ["dev", "dev:ssl", "start", "serve"]
        )
    }

    func testMissingOrMalformedPackageJSONReturnsNil() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        XCTAssertNil(PackageJSONInspector.scripts(inDirectory: directory.path))

        try Data("not json".utf8).write(to: directory.appendingPathComponent("package.json"))
        XCTAssertNil(PackageJSONInspector.scripts(inDirectory: directory.path))
    }

    func testPreferredSelectionFallsBackToFirstScript() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        try writePackageJSON(
            to: directory,
            object: ["scripts": ["lint": "eslint .", "build": "vite build"]]
        )
        let scripts = try XCTUnwrap(PackageJSONInspector.scripts(inDirectory: directory.path))

        XCTAssertEqual(PackageJSONInspector.preferredSelection(scripts), ["build"])
    }

    func testPackageManagerDetectionAndCommandGeneration() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        XCTAssertEqual(PackageJSONInspector.packageManager(inDirectory: directory.path), "npm")
        XCTAssertEqual(PackageJSONInspector.command(for: "dev", directory: directory.path), "npm run dev")

        try Data().write(to: directory.appendingPathComponent("pnpm-lock.yaml"))
        XCTAssertEqual(PackageJSONInspector.packageManager(inDirectory: directory.path), "pnpm")
        XCTAssertEqual(PackageJSONInspector.command(for: "dev", directory: directory.path), "pnpm dev")
        XCTAssertEqual(PackageJSONInspector.command(for: "dev:ssl", directory: directory.path), "pnpm run dev:ssl")
        XCTAssertEqual(PackageJSONInspector.command(for: "build", directory: directory.path), "pnpm run build")
    }

    func testYarnAndBunLockfilesTakePrecedenceOverPackageManagerField() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        try writePackageJSON(to: directory, object: ["packageManager": "npm@10.0.0"])
        XCTAssertEqual(PackageJSONInspector.packageManager(inDirectory: directory.path), "npm")

        try Data().write(to: directory.appendingPathComponent("yarn.lock"))
        XCTAssertEqual(PackageJSONInspector.packageManager(inDirectory: directory.path), "yarn")
        XCTAssertEqual(PackageJSONInspector.command(for: "dev", directory: directory.path), "yarn dev")

        try FileManager.default.removeItem(at: directory.appendingPathComponent("yarn.lock"))
        try Data().write(to: directory.appendingPathComponent("bun.lock"))
        XCTAssertEqual(PackageJSONInspector.packageManager(inDirectory: directory.path), "bun")
        XCTAssertEqual(PackageJSONInspector.command(for: "dev", directory: directory.path), "bun run dev")
    }

    func testRunScriptClassification() {
        XCTAssertTrue(PackageJSONInspector.isRunScript("dev"))
        XCTAssertTrue(PackageJSONInspector.isRunScript("dev:ssl"))
        XCTAssertTrue(PackageJSONInspector.isRunScript("Start"))
        XCTAssertTrue(PackageJSONInspector.isRunScript("serve:api"))
        XCTAssertFalse(PackageJSONInspector.isRunScript("build"))
        XCTAssertFalse(PackageJSONInspector.isRunScript("dev-tools"))
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-pkg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writePackageJSON(to directory: URL, object: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted])
        try data.write(to: directory.appendingPathComponent("package.json"))
    }
}
