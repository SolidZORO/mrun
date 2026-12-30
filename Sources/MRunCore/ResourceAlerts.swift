import Foundation

public struct ResourceSample: Equatable, Sendable {
    public let timestamp: Date
    public let cpuPercent: Double
    public let memoryBytes: UInt64

    public init(timestamp: Date, cpuPercent: Double, memoryBytes: UInt64) {
        self.timestamp = timestamp
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
    }
}

public enum ResourceAlertKind: Equatable, Sendable {
    case cpu(Double)
    case memoryMB(Double)
}

public enum ResourceAlertEvaluator {
    public static func evaluate(
        cpuPercent: Double,
        memoryBytes: UInt64,
        cpuThreshold: Double,
        memoryThresholdMB: Double
    ) -> [ResourceAlertKind] {
        var alerts: [ResourceAlertKind] = []
        if cpuThreshold > 0, cpuPercent >= cpuThreshold {
            alerts.append(.cpu(cpuPercent))
        }
        if memoryThresholdMB > 0 {
            let memoryMB = Double(memoryBytes) / (1024 * 1024)
            if memoryMB >= memoryThresholdMB {
                alerts.append(.memoryMB(memoryMB))
            }
        }
        return alerts
    }
}
