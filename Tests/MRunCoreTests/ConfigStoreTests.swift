import XCTest
@testable import MRunCore

final class ConfigStoreTests: XCTestCase {
    func testRoundTripPersistsTabsServicesAndSelections() throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let api = Service(name: "API", directory: "/tmp/project-api", command: "pnpm dev", enabled: true)
        let h5 = Service(name: "H5", directory: "/tmp/project-h5", command: "pnpm dev:ssl", enabled: false)
        let workspace = Workspace(name: "Demo", services: [api, h5])
        var config = AppConfig(
            selectedWorkspaceID: workspace.id,
            selectedServiceByWorkspace: [workspace.id.uuidString: h5.id],
            terminalTheme: .matrix,
            terminalBackgroundOpacity: 0.62,
            terminalFontSize: 16,
            splitMode: .horizontal,
            autoUpdate: false,
            workspaces: [workspace]
        )
        config.normalizeSelections()

        let store = ConfigStore(url: root.appendingPathComponent("nested/config.json"))
        try store.save(config)

        let loaded = store.loadOrCreate()
        XCTAssertNil(loaded.notice)
        XCTAssertEqual(loaded.config, config)
        XCTAssertFalse(loaded.config.workspaces[0].services[1].enabled)
        XCTAssertEqual(loaded.config.terminalTheme, .matrix)
        XCTAssertEqual(loaded.config.terminalBackgroundOpacity, 0.62)
        XCTAssertEqual(loaded.config.terminalFontSize, 16)
        XCTAssertEqual(loaded.config.splitMode, .horizontal)
        XCTAssertFalse(loaded.config.autoUpdate)
    }

    func testLegacyConfigWithoutThemeDefaultsToMonokai() throws {
        let json = """
        {
          "version": 1,
          "workspaces": [
            {
              "id": "\(UUID().uuidString)",
              "name": "Legacy",
              "services": [
                {
                  "id": "\(UUID().uuidString)",
                  "name": "API",
                  "directory": "/tmp/api",
                  "command": "pnpm dev",
                  "enabled": true
                }
              ]
            }
          ]
        }
        """
        let config = try JSONDecoder().decode(AppConfig.self, from: Data(json.utf8))
        XCTAssertEqual(config.terminalTheme, .monokai)
        XCTAssertNil(config.terminalBackgroundOpacity)
        XCTAssertEqual(config.terminalFontSize, AppConfig.defaultTerminalFontSize)
        XCTAssertEqual(AppConfig.defaultTerminalFontSize, 12)
        XCTAssertEqual(AppConfig.minimumTerminalFontSize, 5)
        XCTAssertEqual(AppConfig.maximumTerminalFontSize, 20)
        XCTAssertEqual(config.splitMode, .off)
        XCTAssertTrue(config.autoUpdate)
    }

    func testTerminalFontSizeClampsToSupportedRange() throws {
        let workspace = Workspace(
            name: "Site",
            services: [Service(name: "Web", directory: "/tmp/site")]
        )

        let tooLarge = AppConfig(terminalFontSize: 99, workspaces: [workspace])
        XCTAssertEqual(tooLarge.effectiveTerminalFontSize, AppConfig.maximumTerminalFontSize)

        let tooSmall = AppConfig(terminalFontSize: 1, workspaces: [workspace])
        XCTAssertEqual(tooSmall.effectiveTerminalFontSize, AppConfig.minimumTerminalFontSize)

        let normal = AppConfig(terminalFontSize: 15, workspaces: [workspace])
        XCTAssertEqual(normal.effectiveTerminalFontSize, 15)
    }

    func testNormalizationSelectsExistingWorkspaceAndService() {
        let workspace = Workspace(
            name: "Site",
            services: [Service(name: "Web", directory: "/tmp/site")]
        )
        var config = AppConfig(
            selectedWorkspaceID: UUID(),
            selectedServiceByWorkspace: [workspace.id.uuidString: UUID()],
            workspaces: [workspace]
        )

        config.normalizeSelections()

        XCTAssertEqual(config.selectedWorkspaceID, workspace.id)
        XCTAssertEqual(
            config.selectedServiceByWorkspace[workspace.id.uuidString],
            workspace.services[0].id
        )
    }

    func testMinimalServiceJSONUsesCommandAndEnabledDefaults() throws {
        let id = UUID()
        let json = """
        {
          "id": "\(id.uuidString)",
          "name": "API",
          "directory": "/tmp/api"
        }
        """
        let service = try JSONDecoder().decode(Service.self, from: Data(json.utf8))
        XCTAssertEqual(service.command, "pnpm dev")
        XCTAssertTrue(service.enabled)
    }

    func testCorruptConfigIsBackedUpAndReplaced() throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let url = root.appendingPathComponent("config.json")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("not-json".utf8).write(to: url)

        let result = ConfigStore(url: url).loadOrCreate()
        XCTAssertNotNil(result.notice)
        XCTAssertFalse(result.config.workspaces.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertTrue(files.contains(where: { $0.contains(".invalid-") }))
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-tests-\(UUID().uuidString)", isDirectory: true)
    }
}
