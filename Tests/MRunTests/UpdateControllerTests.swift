import Combine
import XCTest
@testable import MRun
@testable import MRunCore

@MainActor
final class UpdateControllerTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "mrun-update-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testLaterDefersPromptAndPersistsHistory() async {
        let manifest = makeManifest(version: "0.2.0")
        var promptCalls = 0
        let controller = makeController(
            manifest: manifest,
            promptHandler: { _, _ in
                promptCalls += 1
                return .later
            }
        )

        await controller.checkForUpdates(userInitiated: false)

        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(promptCalls, 1)
        XCTAssertNotNil(controller.lastCheckedAt)
        XCTAssertEqual(
            controller.history.first { $0.title.contains("发现新版本") }?.detail,
            manifest.notes
        )
        XCTAssertTrue(controller.history.contains { $0.title.contains("发现新版本 v0.2.0") })
        XCTAssertTrue(controller.history.contains { $0.title.contains("稍后提醒 v0.2.0") })

        await controller.checkForUpdates(userInitiated: false)
        XCTAssertEqual(promptCalls, 1)
        XCTAssertEqual(controller.state, .idle)

        let restored = UpdateController(
            currentVersion: "0.1.0",
            manifestURL: URL(string: "https://example.com/version.json")!,
            userDefaults: defaults,
            manifestLoader: { manifest },
            promptHandler: { _, _ in .later }
        )
        XCTAssertNotNil(restored.lastCheckedAt)
        XCTAssertFalse(restored.history.isEmpty)
    }

    func testNeverRemindDisablesAutoUpdate() async {
        let manifest = makeManifest(version: "0.2.0")
        var disabled = false
        let controller = makeController(
            manifest: manifest,
            promptHandler: { _, _ in .neverRemind }
        )
        controller.disableAutoUpdate = { disabled = true }

        await controller.checkForUpdates(userInitiated: false)

        XCTAssertTrue(disabled)
        XCTAssertFalse(controller.autoUpdateEnabled)
        XCTAssertEqual(controller.state, .idle)
        XCTAssertTrue(controller.history.contains { $0.title.contains("已关闭自动更新") })
    }

    func testUpToDateAndFailureRecordHistory() async {
        let upToDateController = makeController(manifest: makeManifest(version: "0.1.0"))
        await upToDateController.checkForUpdates(userInitiated: false)
        XCTAssertEqual(upToDateController.state, .upToDate)
        XCTAssertNotNil(upToDateController.lastCheckedAt)
        XCTAssertTrue(upToDateController.history.contains { $0.title.contains("已是最新版本") })

        let failingController = UpdateController(
            currentVersion: "0.1.0",
            manifestURL: URL(string: "https://example.com/version.json")!,
            userDefaults: defaults,
            manifestLoader: { throw URLError(.notConnectedToInternet) },
            promptHandler: { _, _ in .later }
        )
        await failingController.checkForUpdates(userInitiated: false)

        guard case .failed = failingController.state else {
            return XCTFail("Expected failed state, got \(failingController.state)")
        }
        XCTAssertTrue(failingController.history.contains { $0.title.contains("检查更新失败") })
    }

    func testAutomaticCheckSkippedWhenAutoUpdateDisabled() async {
        let manifest = makeManifest(version: "0.2.0")
        var loadCalls = 0
        let controller = UpdateController(
            currentVersion: "0.1.0",
            manifestURL: URL(string: "https://example.com/version.json")!,
            userDefaults: defaults,
            manifestLoader: {
                loadCalls += 1
                return manifest
            },
            promptHandler: { _, _ in .later }
        )
        controller.autoUpdateEnabled = false

        await controller.checkForUpdates(userInitiated: false)

        XCTAssertEqual(loadCalls, 0)
        XCTAssertEqual(controller.state, .idle)
    }

    func testDownloadFailureWithNotesAndProgress() async {
        let manifest = makeManifest(version: "0.2.0")
        MockURLProtocol.handler = { _ in
            let response = HTTPURLResponse(
                url: URL(string: "https://example.com/update.zip")!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "4"]
            )!
            return (response, Data("test".utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let controller = UpdateController(
            currentVersion: "0.1.0",
            manifestURL: URL(string: "https://example.com/version.json")!,
            userDefaults: defaults,
            manifestLoader: { manifest },
            promptHandler: { _, _ in .updateNow },
            downloadSessionConfiguration: configuration,
            appBundleURL: URL(fileURLWithPath: "/tmp/mrun-test-fake.app"),
            bundleIdentifier: "dev.mrun.test"
        )

        var observedStates: [UpdateController.State] = []
        let cancellable = controller.$state.sink { observedStates.append($0) }
        defer { cancellable.cancel() }

        await controller.checkForUpdates(userInitiated: false)

        XCTAssertTrue(
            observedStates.contains {
                if case .downloading = $0 { return true }
                return false
            },
            "Expected to observe downloading state, got \(observedStates)"
        )
        guard case .downloadFailed(let failedManifest, let message) = controller.state else {
            return XCTFail("Expected downloadFailed, got \(controller.state)")
        }
        XCTAssertEqual(failedManifest, manifest)
        XCTAssertFalse(message.isEmpty)
        XCTAssertTrue(controller.history.contains { $0.title.contains("下载失败") })
    }

    func testCancelPauseRetryAndDiscardDownload() async {
        let manifest = makeManifest(version: "0.2.0")
        MockURLProtocol.holdOpen = true
        MockURLProtocol.handler = { _ in
            let response = HTTPURLResponse(
                url: URL(string: "https://example.com/update.zip")!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "1000"]
            )!
            return (response, Data(repeating: 0x41, count: 16))
        }
        defer {
            MockURLProtocol.handler = nil
            MockURLProtocol.holdOpen = false
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let controller = UpdateController(
            currentVersion: "0.1.0",
            manifestURL: URL(string: "https://example.com/version.json")!,
            userDefaults: defaults,
            manifestLoader: { manifest },
            promptHandler: { _, _ in .updateNow },
            downloadSessionConfiguration: configuration,
            appBundleURL: URL(fileURLWithPath: "/tmp/mrun-test-fake.app"),
            bundleIdentifier: "dev.mrun.test"
        )

        let checkTask = Task { await controller.checkForUpdates(userInitiated: false) }
        let started = await waitUntil {
            if case .downloading = controller.state { return true }
            return false
        }
        XCTAssertTrue(started, "Download did not start, state: \(controller.state)")

        controller.cancelDownload()
        guard case .paused(let pausedManifest, _) = controller.state else {
            checkTask.cancel()
            return XCTFail("Expected paused state, got \(controller.state)")
        }
        XCTAssertEqual(pausedManifest, manifest)
        await checkTask.value

        guard case .paused = controller.state else {
            return XCTFail("Expected paused after cancel settled, got \(controller.state)")
        }
        XCTAssertTrue(controller.history.contains { $0.title.contains("已暂停下载") })

        MockURLProtocol.holdOpen = false
        controller.retryDownload()
        let retried = await waitUntil(timeout: 5) {
            if case .downloadFailed = controller.state { return true }
            return false
        }
        XCTAssertTrue(retried, "Retry did not finish, state: \(controller.state)")
        XCTAssertTrue(controller.history.contains { $0.title.contains("开始下载") })

        controller.discardPendingDownload()
        XCTAssertEqual(controller.state, .idle)
    }

    private func makeManifest(version: String) -> ReleaseManifest {
        ReleaseManifest(
            version: version,
            tag: "v\(version)",
            notes: "- 新增终端搜索\n- 修复下载取消",
            downloadURL: "https://example.com/mrun_v\(version)_macos_arm64.zip",
            releaseURL: "https://example.com/releases/tag/v\(version)",
            sha256: String(repeating: "a", count: 64)
        )
    }

    private func makeController(
        manifest: ReleaseManifest,
        promptHandler: @escaping (ReleaseManifest, Bool) -> UpdatePromptChoice = { _, _ in .later }
    ) -> UpdateController {
        UpdateController(
            currentVersion: "0.1.0",
            manifestURL: URL(string: "https://example.com/version.json")!,
            userDefaults: defaults,
            manifestLoader: { manifest },
            promptHandler: promptHandler
        )
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var holdOpen = false

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            if !Self.holdOpen {
                client?.urlProtocolDidFinishLoading(self)
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
