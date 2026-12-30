import Foundation

public struct PackageScript: Equatable, Sendable, Identifiable {
    public var name: String
    public var command: String

    public var id: String { name }

    public init(name: String, command: String) {
        self.name = name
        self.command = command
    }
}

public enum PackageJSONInspector {
    public static func scripts(inDirectory directory: String) -> [PackageScript]? {
        let path = NSString(string: directory).expandingTildeInPath
        let url = URL(fileURLWithPath: path, isDirectory: true)
            .appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let scripts = object["scripts"] as? [String: Any] else {
            return nil
        }
        return scripts
            .compactMap { key, value -> PackageScript? in
                guard let command = value as? String else { return nil }
                return PackageScript(name: key, command: command)
            }
            .sorted { lhs, rhs in
                let lhsRank = defaultPriority(lhs.name)
                let rhsRank = defaultPriority(rhs.name)
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    public static func preferredSelection(_ scripts: [PackageScript]) -> Set<String> {
        let selected = scripts
            .map(\.name)
            .filter { isRunScript($0) }
        return Set(selected.isEmpty ? scripts.prefix(1).map(\.name) : selected)
    }

    public static func isRunScript(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered == "dev"
            || lowered.hasPrefix("dev:")
            || lowered == "start"
            || lowered.hasPrefix("start:")
            || lowered == "serve"
            || lowered.hasPrefix("serve:")
    }

    public static func packageManager(inDirectory directory: String) -> String {
        let path = NSString(string: directory).expandingTildeInPath
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: "\(path)/pnpm-lock.yaml") {
            return "pnpm"
        }
        if fileManager.fileExists(atPath: "\(path)/yarn.lock") {
            return "yarn"
        }
        if fileManager.fileExists(atPath: "\(path)/bun.lockb")
            || fileManager.fileExists(atPath: "\(path)/bun.lock") {
            return "bun"
        }
        if let data = try? Data(contentsOf: URL(fileURLWithPath: "\(path)/package.json")),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let manager = object["packageManager"] as? String {
            let name = manager.split(separator: "@").first.map(String.init) ?? ""
            if ["pnpm", "yarn", "bun", "npm"].contains(name) {
                return name
            }
        }
        return "npm"
    }

    public static func command(for script: String, directory: String) -> String {
        let manager = packageManager(inDirectory: directory)
        let clean = script.trimmingCharacters(in: .whitespacesAndNewlines)
        switch manager {
        case "pnpm":
            return ["dev", "start", "serve"].contains(clean) ? "pnpm \(clean)" : "pnpm run \(clean)"
        case "yarn":
            return "yarn \(clean)"
        case "bun":
            return "bun run \(clean)"
        default:
            return "npm run \(clean)"
        }
    }

    private static func defaultPriority(_ name: String) -> Int {
        let lowered = name.lowercased()
        if lowered == "dev" { return 0 }
        if lowered.hasPrefix("dev:") { return 1 }
        if lowered == "start" { return 2 }
        if lowered.hasPrefix("start:") { return 3 }
        if lowered == "serve" { return 4 }
        if lowered.hasPrefix("serve:") { return 5 }
        return 10
    }
}
