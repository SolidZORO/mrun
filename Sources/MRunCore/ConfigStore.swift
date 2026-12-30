import Foundation

public struct ConfigLoadResult: Sendable {
    public var config: AppConfig
    public var notice: String?

    public init(config: AppConfig, notice: String? = nil) {
        self.config = config
        self.notice = notice
    }
}

public struct ConfigStore: Sendable {
    public let url: URL

    public init(url: URL = ConfigStore.defaultURL()) {
        self.url = url
    }

    public static func defaultURL(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let override = environment["MRUN_CONFIG_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            let expanded = NSString(string: override).expandingTildeInPath
            return URL(fileURLWithPath: expanded)
        }

        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("mrun", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    public func loadOrCreate() -> ConfigLoadResult {
        if !FileManager.default.fileExists(atPath: url.path) {
            let config = DefaultConfig.make()
            do {
                try save(config)
                return ConfigLoadResult(config: config)
            } catch {
                return ConfigLoadResult(
                    config: config,
                    notice: "无法创建配置文件：\(error.localizedDescription)"
                )
            }
        }

        do {
            let data = try Data(contentsOf: url)
            var config = try JSONDecoder().decode(AppConfig.self, from: data)
            config.normalizeSelections()
            if config.workspaces.isEmpty {
                config = DefaultConfig.make()
                try save(config)
            }
            return ConfigLoadResult(config: config)
        } catch {
            let backupURL = invalidConfigBackupURL()
            var backupMessage = ""
            do {
                try FileManager.default.moveItem(at: url, to: backupURL)
                backupMessage = "原文件已备份到 \(backupURL.path)。"
            } catch {
                backupMessage = "原文件备份失败：\(error.localizedDescription)。"
            }

            let fallback = DefaultConfig.make()
            try? save(fallback)
            return ConfigLoadResult(
                config: fallback,
                notice: "配置文件无法读取，已重新生成。\(backupMessage)"
            )
        }
    }

    public func save(_ config: AppConfig) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(config)
        try data.write(to: url, options: .atomic)
    }

    private func invalidConfigBackupURL() -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = formatter.string(from: Date())
        let base = url.deletingPathExtension()
        return base
            .deletingLastPathComponent()
            .appendingPathComponent("\(base.lastPathComponent).invalid-\(suffix).json")
    }
}
