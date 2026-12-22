import Foundation

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    public static let key = "app.language"
    public var id: String { rawValue }
    public var locale: Locale { Locale(identifier: rawValue) }

    public static func load(appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) -> Self {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        return defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .simplifiedChinese
    }

    public func localized(_ chinese: String, _ english: String) -> String {
        switch self {
        case .simplifiedChinese: chinese
        case .english: english
        }
    }
}
