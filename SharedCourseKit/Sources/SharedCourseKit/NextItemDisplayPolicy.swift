import Foundation

/// How much a Lock Screen widget reveals to anyone who can see the phone.
public enum LockScreenDetail: String, CaseIterable, Identifiable, Sendable {
    case nameAndLocation
    case nameOnly
    case timeOnly

    public static let key = "settings.widget.lockScreenDetail"
    public static let defaultValue = LockScreenDetail.nameAndLocation
    /// Whether Lock Screen widgets include events. Classes are always included.
    public static let showsEventsKey = "settings.widget.lockScreenShowsEvents"
    public static let defaultShowsEvents = true
    public var id: String { rawValue }

    public static func load(appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) -> Self {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        return defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? defaultValue
    }
}

/// What a Lock Screen widget does with a piece of information while the Always-On display is dimmed.
public enum AlwaysOnStyle: String, CaseIterable, Identifiable, Sendable {
    case show
    case grayBox
    case hide

    public static let timeKey = "settings.widget.alwaysOn.time"
    public static let nameKey = "settings.widget.alwaysOn.name"
    public static let locationKey = "settings.widget.alwaysOn.location"
    public var id: String { rawValue }

    public static func load(_ key: String, appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) -> Self {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        return defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .show
    }
}

public struct NextItemDisplayPolicy: Codable, Equatable, Sendable {
    public static let durationProgressPercentageKey = "settings.widget.durationProgressPercentage"
    public static let pointEventGraceMinutesKey = "settings.widget.pointEventGraceMinutes"
    public static let onlyShowsTodayKey = "settings.widget.onlyShowsToday"
    public static let defaultDurationProgressPercentage = 10
    public static let defaultPointEventGraceMinutes = 10
    public static let defaultOnlyShowsToday = true

    public var durationProgressPercentage: Int
    public var pointEventGraceMinutes: Int
    public var onlyShowsToday: Bool

    public init(
        durationProgressPercentage: Int = Self.defaultDurationProgressPercentage,
        pointEventGraceMinutes: Int = Self.defaultPointEventGraceMinutes,
        onlyShowsToday: Bool = Self.defaultOnlyShowsToday
    ) {
        self.durationProgressPercentage = min(100, max(0, durationProgressPercentage))
        self.pointEventGraceMinutes = max(0, pointEventGraceMinutes)
        self.onlyShowsToday = onlyShowsToday
    }

    public static let defaultValue = NextItemDisplayPolicy()

    public static func load(appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) -> NextItemDisplayPolicy {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        return NextItemDisplayPolicy(
            durationProgressPercentage: defaults.object(forKey: durationProgressPercentageKey) as? Int ?? defaultDurationProgressPercentage,
            pointEventGraceMinutes: defaults.object(forKey: pointEventGraceMinutesKey) as? Int ?? defaultPointEventGraceMinutes,
            onlyShowsToday: defaults.object(forKey: onlyShowsTodayKey) as? Bool ?? defaultOnlyShowsToday
        )
    }

    public static func save(
        _ policy: NextItemDisplayPolicy,
        appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier
    ) {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        defaults.set(policy.durationProgressPercentage, forKey: durationProgressPercentageKey)
        defaults.set(policy.pointEventGraceMinutes, forKey: pointEventGraceMinutesKey)
        defaults.set(policy.onlyShowsToday, forKey: onlyShowsTodayKey)
    }
}
