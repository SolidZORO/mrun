import XCTest
@testable import MRunCore

final class ResourceAlertsTests: XCTestCase {
    func testNoAlertsBelowThresholds() {
        let alerts = ResourceAlertEvaluator.evaluate(
            cpuPercent: 10,
            memoryBytes: 100 * 1024 * 1024,
            cpuThreshold: 90,
            memoryThresholdMB: 2048
        )
        XCTAssertTrue(alerts.isEmpty)
    }

    func testCPUAndMemoryAlerts() {
        let alerts = ResourceAlertEvaluator.evaluate(
            cpuPercent: 95.5,
            memoryBytes: 3 * 1024 * 1024 * 1024,
            cpuThreshold: 90,
            memoryThresholdMB: 2048
        )

        XCTAssertEqual(alerts.count, 2)
        XCTAssertEqual(alerts[0], .cpu(95.5))
        if case .memoryMB(let value) = alerts[1] {
            XCTAssertEqual(value, 3072, accuracy: 0.01)
        } else {
            XCTFail("Expected memory alert")
        }
    }

    func testZeroThresholdDisablesAlert() {
        let alerts = ResourceAlertEvaluator.evaluate(
            cpuPercent: 200,
            memoryBytes: UInt64.max / 2,
            cpuThreshold: 0,
            memoryThresholdMB: 0
        )
        XCTAssertTrue(alerts.isEmpty)
    }
}
