import Foundation

struct SessionProcess: Equatable, Sendable, Identifiable {
    var pid: pid_t
    var parentPID: pid_t
    var cpuPercent: Double
    var memoryBytes: UInt64
    var command: String

    var id: pid_t { pid }
}

struct SessionMetrics: Equatable, Sendable {
    var processCount: Int = 0
    var cpuPercent: Double = 0
    var memoryBytes: UInt64 = 0
    var listeningPorts: [Int] = []
    var processes: [SessionProcess] = []

    static let empty = SessionMetrics()
}

enum ProcessMetricsSampler {
    static func sample(processGroupID: pid_t) async -> SessionMetrics {
        await Task.detached(priority: .utility) {
            sampleSynchronously(processGroupID: processGroupID)
        }.value
    }

    private static func sampleSynchronously(processGroupID: pid_t) -> SessionMetrics {
        let processList = run(
            executable: "/bin/ps",
            arguments: ["-axo", "pgid=,pid=,ppid=,%cpu=,rss=,command="]
        )

        var memberPIDs: [pid_t] = []
        var cpuPercent: Double = 0
        var memoryKilobytes: UInt64 = 0
        var processes: [SessionProcess] = []

        for line in processList.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard fields.count >= 5,
                  let pgid = pid_t(fields[0]),
                  pgid == processGroupID,
                  let pid = pid_t(fields[1]),
                  let ppid = pid_t(fields[2]),
                  let cpu = Double(fields[3]),
                  let rss = UInt64(fields[4]) else {
                continue
            }
            let command = fields.count > 5
                ? String(fields[5]).trimmingCharacters(in: .whitespaces)
                : ""
            memberPIDs.append(pid)
            cpuPercent += cpu
            memoryKilobytes += rss
            processes.append(
                SessionProcess(
                    pid: pid,
                    parentPID: ppid,
                    cpuPercent: cpu,
                    memoryBytes: rss * 1024,
                    command: command
                )
            )
        }

        guard !memberPIDs.isEmpty else {
            return .empty
        }

        let ports = listeningPorts(for: memberPIDs)
        return SessionMetrics(
            processCount: memberPIDs.count,
            cpuPercent: cpuPercent,
            memoryBytes: memoryKilobytes * 1024,
            listeningPorts: ports,
            processes: processes.sorted { $0.pid < $1.pid }
        )
    }

    private static func listeningPorts(for pids: [pid_t]) -> [Int] {
        let pidList = pids.map(String.init).joined(separator: ",")
        let output = run(
            executable: "/usr/sbin/lsof",
            arguments: ["-nP", "-a", "-iTCP", "-sTCP:LISTEN", "-Fn", "-p", pidList]
        )
        return listeningPorts(fromLsofOutput: output)
    }

    static func listeningPorts(fromLsofOutput output: String) -> [Int] {
        var ports = Set<Int>()
        for line in output.split(whereSeparator: \.isNewline) where line.hasPrefix("n") {
            let endpoint = line.dropFirst()
            guard let separator = endpoint.lastIndex(of: ":"),
                  let port = Int(endpoint[endpoint.index(after: separator)...]) else {
                continue
            }
            ports.insert(port)
        }
        return ports.sorted()
    }

    private static func run(executable: String, arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return "" }
            return String(decoding: data, as: UTF8.self)
        } catch {
            return ""
        }
    }
}

enum RuntimeFormat {
    static func duration(from startDate: Date, to endDate: Date) -> String {
        let totalSeconds = max(0, Int(endDate.timeIntervalSince(startDate)))
        let days = totalSeconds / 86_400
        let hours = (totalSeconds % 86_400) / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60

        if days > 0 {
            return "\(days)天 \(hours)时"
        }
        if hours > 0 {
            return "\(hours)时 \(minutes)分"
        }
        if minutes > 0 {
            return "\(minutes)分 \(seconds)秒"
        }
        return "\(seconds)秒"
    }

    static func memory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    static func cpu(_ percent: Double) -> String {
        if percent >= 10 {
            return String(format: "%.0f%%", percent)
        }
        return String(format: "%.1f%%", percent)
    }

    static func ports(_ ports: [Int]) -> String {
        let visible = ports.prefix(3).map(String.init).joined(separator: ", ")
        return ports.count > 3 ? "\(visible) +\(ports.count - 3)" : visible
    }

    static func localhostURL(for port: Int) -> URL? {
        guard (1...65_535).contains(port) else { return nil }
        return URL(string: "http://localhost:\(port)")
    }
}
