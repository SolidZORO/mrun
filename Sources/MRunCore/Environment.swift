import Foundation

public struct EnvironmentEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var key: String
    public var value: String
    public var enabled: Bool

    public init(id: UUID = UUID(), key: String, value: String, enabled: Bool = true) {
        self.id = id
        self.key = key
        self.value = value
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case key
        case value
        case enabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        key = try container.decodeIfPresent(String.self, forKey: .key) ?? ""
        value = try container.decodeIfPresent(String.self, forKey: .value) ?? ""
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

public enum EnvironmentResolver {
    public static func isValidKey(_ raw: String) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains("=") else { return false }
        guard let first = key.unicodeScalars.first else { return false }
        guard CharacterSet.letters.contains(first) || first == "_" else { return false }
        return key.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || $0 == "_"
        }
    }

    public static func dictionary(from entries: [EnvironmentEntry]) -> [String: String] {
        var result: [String: String] = [:]
        for entry in entries where entry.enabled {
            let key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidKey(key) else { continue }
            result[key] = expand(entry.value)
        }
        return result
    }

    public static func merge(
        base: [String: String],
        workspace: [EnvironmentEntry],
        service: [EnvironmentEntry]
    ) -> [String: String] {
        var result = base
        for (key, value) in dictionary(from: workspace) {
            result[key] = value
        }
        for (key, value) in dictionary(from: service) {
            result[key] = value
        }
        return result
    }

    public static func invalidKeys(in entries: [EnvironmentEntry]) -> [String] {
        entries
            .filter(\.enabled)
            .map(\.key)
            .filter { !isValidKey($0) }
    }

    public static func expand(_ value: String) -> String {
        guard value == "~" || value.hasPrefix("~/") else { return value }
        return NSString(string: value).expandingTildeInPath
    }
}
