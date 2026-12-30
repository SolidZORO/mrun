import XCTest
@testable import MRun

final class ProcessMetricsTests: XCTestCase {
    func testListeningPortsParsesIPv4IPv6AndDeduplicates() {
        let output = """
        p123
        f12
        n*:3000
        f13
        n127.0.0.1:5173
        f14
        n[::1]:8080
        f15
        n127.0.0.1:3000
        """

        XCTAssertEqual(
            ProcessMetricsSampler.listeningPorts(fromLsofOutput: output),
            [3000, 5173, 8080]
        )
    }

    func testRuntimeFormatDuration() {
        let start = Date(timeIntervalSince1970: 1_000)

        XCTAssertEqual(RuntimeFormat.duration(from: start, to: start), "0秒")
        XCTAssertEqual(RuntimeFormat.duration(from: start, to: start.addingTimeInterval(65)), "1分 5秒")
        XCTAssertEqual(RuntimeFormat.duration(from: start, to: start.addingTimeInterval(3_660)), "1时 1分")
        XCTAssertEqual(RuntimeFormat.duration(from: start, to: start.addingTimeInterval(90_000)), "1天 1时")
    }

    func testRuntimeFormatCPUAndPorts() {
        XCTAssertEqual(RuntimeFormat.cpu(0.4), "0.4%")
        XCTAssertEqual(RuntimeFormat.cpu(25.0), "25%")
        XCTAssertEqual(RuntimeFormat.ports([3000]), "3000")
        XCTAssertEqual(RuntimeFormat.ports([3000, 5173, 8080, 9000]), "3000, 5173, 8080 +1")
    }
}
