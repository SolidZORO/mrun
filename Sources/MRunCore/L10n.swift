import Foundation

public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"

    public var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

public enum L10n {
    nonisolated(unsafe) public static var language: AppLanguage = .zhHans

    public static func t(_ zh: String, _ en: String) -> String {
        language == .en ? en : zh
    }
}
