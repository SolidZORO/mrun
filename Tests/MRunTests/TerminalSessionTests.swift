import AppKit
import XCTest
@testable import MRun
@testable import MRunCore

final class TerminalSessionTests: XCTestCase {
    @MainActor
    func testStartRestartAndStopTerminateTheWholeProcessGroup() async throws {
        _ = NSApplication.shared

        let pidFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-session-\(UUID().uuidString).pid")
        defer { try? FileManager.default.removeItem(at: pidFile) }

        let service = Service(
            name: "Test",
            directory: FileManager.default.temporaryDirectory.path,
            command: "echo $$ > '\(pidFile.path)'; /bin/sleep 60"
        )
        let session = TerminalSession(service: service, theme: .monokai)
        defer { session.shutdownSynchronously() }

        session.start()
        let firstPID = try await waitForPID(in: pidFile)
        XCTAssertTrue(session.isActive)
        XCTAssertTrue(isProcessGroupAlive(firstPID))
        XCTAssertNotNil(session.startedAt)

        let metricsReady = await waitUntil(timeout: 8) {
            session.metrics.processCount >= 1 && session.metrics.memoryBytes > 0
        }
        XCTAssertTrue(metricsReady)

        session.restart()
        let secondPID = try await waitForPID(in: pidFile, differentFrom: firstPID)
        XCTAssertNotEqual(secondPID, firstPID)
        XCTAssertTrue(session.isActive)
        let firstGroupStopped = await waitUntil { !self.isProcessGroupAlive(firstPID) }
        XCTAssertTrue(firstGroupStopped)
        XCTAssertTrue(isProcessGroupAlive(secondPID))

        session.stop()
        let stopped = await waitUntil { session.status == .idle }
        XCTAssertTrue(stopped)
        let secondGroupStopped = await waitUntil { !self.isProcessGroupAlive(secondPID) }
        XCTAssertTrue(secondGroupStopped)
    }

    @MainActor
    func testRegistryShutdownTerminatesActiveProcessGroups() async throws {
        _ = NSApplication.shared

        let pidFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrun-shutdown-\(UUID().uuidString).pid")
        defer { try? FileManager.default.removeItem(at: pidFile) }

        let service = Service(
            name: "ShutdownTest",
            directory: FileManager.default.temporaryDirectory.path,
            command: "echo $$ > '\(pidFile.path)'; /bin/sleep 60"
        )
        let session = TerminalSession(service: service, theme: .monokai)
        defer { session.shutdownSynchronously() }

        session.start()
        let pid = try await waitForPID(in: pidFile)
        XCTAssertTrue(isProcessGroupAlive(pid))

        TerminalRegistry.shared.terminateAllSynchronously()

        let groupStopped = await waitUntil { !self.isProcessGroupAlive(pid) }
        XCTAssertTrue(groupStopped)
    }

    @MainActor
    func testTerminalFontSizeAppliesAndClamps() {
        _ = NSApplication.shared

        let service = Service(
            name: "FontTest",
            directory: FileManager.default.temporaryDirectory.path
        )
        let session = TerminalSession(service: service, theme: .monokai, fontSize: 16)
        defer { session.shutdownSynchronously() }

        XCTAssertEqual(session.terminalView.font.pointSize, 16)

        session.applyFontSize(20)
        XCTAssertEqual(session.terminalView.font.pointSize, 20)

        session.applyFontSize(99)
        XCTAssertEqual(
            session.terminalView.font.pointSize,
            CGFloat(AppConfig.maximumTerminalFontSize)
        )

        session.applyFontSize(1)
        XCTAssertEqual(
            session.terminalView.font.pointSize,
            CGFloat(AppConfig.minimumTerminalFontSize)
        )
    }

    @MainActor
    private func waitForPID(
        in url: URL,
        differentFrom previousPID: pid_t? = nil
    ) async throws -> pid_t {
        var foundPID: pid_t?
        let succeeded = await waitUntil(timeout: 8) {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  let value = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
                  value > 0,
                  value != previousPID else {
                return false
            }
            foundPID = value
            return true
        }
        XCTAssertTrue(succeeded, "Timed out waiting for PID file \(url.path)")
        return try XCTUnwrap(foundPID)
    }

    @MainActor
    private func waitUntil(
        timeout: TimeInterval = 5,
        _ condition: () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    private func isProcessGroupAlive(_ processGroupID: pid_t) -> Bool {
        kill(-processGroupID, 0) == 0
    }
}
