import Foundation

public enum AppMetadata {
    public static let fallbackVersion = "0.1.0"
    public static let author = "SolidZORO"
    public static let copyright = "© 2027 by Jason Feng <solidzoro#live.com>"
    public static let githubURL = URL(string: "https://github.com/SolidZORO/mrun")!
    public static let releasesURL = URL(string: "https://github.com/SolidZORO/mrun/releases")!
    public static let versionManifestURL = URL(
        string: "https://github.com/SolidZORO/mrun/releases/latest/download/version.json"
    )!

    public static var currentVersion: String {
        version(in: .main)
    }

    public static func version(in bundle: Bundle) -> String {
        guard let raw = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return fallbackVersion
        }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? fallbackVersion : value
    }
}

public struct ReleaseManifest: Codable, Equatable, Sendable {
    public var version: String
    public var tag: String?
    public var releasedAt: String?
    public var notes: String?
    public var downloadURL: String?
    public var releaseURL: String?
    public var sha256: String?

    public init(
        version: String,
        tag: String? = nil,
        releasedAt: String? = nil,
        notes: String? = nil,
        downloadURL: String? = nil,
        releaseURL: String? = nil,
        sha256: String? = nil
    ) {
        self.version = version
        self.tag = tag
        self.releasedAt = releasedAt
        self.notes = notes
        self.downloadURL = downloadURL
        self.releaseURL = releaseURL
        self.sha256 = sha256
    }

    public var normalizedVersion: String {
        VersionNumber.normalize(version) ?? version.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var download: URL? {
        downloadURL.flatMap { URL(string: $0) }
    }

    public var releasePage: URL? {
        releaseURL.flatMap { URL(string: $0) }
    }

    public func isNewer(than currentVersion: String) -> Bool {
        guard let candidate = VersionNumber(version),
              let current = VersionNumber(currentVersion) else {
            return false
        }
        return candidate > current
    }
}

public struct VersionNumber: Comparable, Equatable, Sendable {
    public let components: [Int]
    public let isPrerelease: Bool

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withoutPrefix: String
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            withoutPrefix = String(trimmed.dropFirst())
        } else {
            withoutPrefix = trimmed
        }
        let parts = withoutPrefix.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard let core = parts.first, !core.isEmpty else { return nil }
        var numbers: [Int] = []
        for piece in core.split(separator: ".", omittingEmptySubsequences: false) {
            guard let number = Int(piece), number >= 0 else { return nil }
            numbers.append(number)
        }
        guard !numbers.isEmpty else { return nil }
        self.components = numbers
        self.isPrerelease = parts.count > 1 && !parts[1].isEmpty
    }

    public static func normalize(_ raw: String) -> String? {
        guard let version = VersionNumber(raw) else { return nil }
        var text = version.components.map(String.init).joined(separator: ".")
        if version.isPrerelease {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let withoutPrefix = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
                ? String(trimmed.dropFirst())
                : trimmed
            if let range = withoutPrefix.range(of: "-") {
                text += String(withoutPrefix[range.lowerBound...])
            }
        }
        return text
    }

    public static func < (lhs: VersionNumber, rhs: VersionNumber) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right {
                return left < right
            }
        }
        if lhs.isPrerelease != rhs.isPrerelease {
            return lhs.isPrerelease && !rhs.isPrerelease
        }
        return false
    }
}
