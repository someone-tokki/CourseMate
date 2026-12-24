import Foundation
import SharedCourseKit
import SwiftUI

enum DraftPersistence {
    private static let prefix = "CourseMate.editorDraft."

    static func load<T: Decodable>(_ type: T.Type, for key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: prefix + key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, for key: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        UserDefaults.standard.set(data, forKey: prefix + key)
    }

    static func clear(_ key: String) {
        UserDefaults.standard.removeObject(forKey: prefix + key)
    }
}

extension AppLanguage {
    var displayName: String {
        switch self {
        case .simplifiedChinese:
            "简体中文"
        case .english:
            "English"
        }
    }
}

enum ScheduleDayViewport: Int, CaseIterable, Identifiable {
    case five = 5
    case seven = 7

    var id: Int { rawValue }

    func title(language: AppLanguage) -> String {
        AppText(language: language).localized("\(rawValue) 天", "\(rawValue) Days")
    }
}

enum ScheduleWeekStart: String, CaseIterable, Identifiable {
    case monday
    case sunday

    var id: String { rawValue }

    var weekday: Weekday {
        switch self {
        case .monday: .monday
        case .sunday: .sunday
        }
    }

    func title(language: AppLanguage) -> String {
        switch self {
        case .monday:
            Weekday.monday.fullTitle(language: language)
        case .sunday:
            Weekday.sunday.fullTitle(language: language)
        }
    }
}

enum ScheduleInitialScrollTarget: String, CaseIterable, Identifiable {
    case defaultStart
    case currentTime
    case today

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .defaultStart:
            text.localized("默认开始时间", "Default Start Time")
        case .currentTime:
            text.localized("当前时间", "Current Time")
        case .today:
            text.localized("今天", "Today")
        }
    }
}

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .system:
            text.localized("跟随系统", "System")
        case .light:
            text.localized("浅色", "Light")
        case .dark:
            text.localized("深色", "Dark")
        }
    }
}

enum CourseBlockDensity: String, CaseIterable, Identifiable {
    case comfortable
    case compact

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .comfortable:
            text.localized("舒适模式", "Comfortable")
        case .compact:
            text.localized("紧凑模式", "Compact")
        }
    }
}

enum WidgetDisplayTarget: String, CaseIterable, Identifiable {
    case nextCourse
    case nextEvent

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .nextCourse:
            text.localized("下一节课", "Next Course")
        case .nextEvent:
            text.localized("下一事件", "Next Event")
        }
    }
}

extension LockScreenDetail {
    func title(language: AppLanguage) -> String {
        switch self {
        case .nameAndLocation: language.localized("课名和地点", "Name and Location")
        case .nameOnly: language.localized("仅课名", "Name Only")
        case .timeOnly: language.localized("仅时间", "Time Only")
        }
    }
}

extension AlwaysOnStyle {
    func title(language: AppLanguage) -> String {
        switch self {
        case .show: language.localized("显示", "Show")
        case .grayBox: language.localized("灰框", "Gray Box")
        case .hide: language.localized("隐藏", "Hide")
        }
    }
}

enum WatchSyncScope: String, CaseIterable, Identifiable {
    case currentSemester
    case allSemesters

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .currentSemester:
            text.localized("只同步当前学期", "Current Semester Only")
        case .allSemesters:
            text.localized("同步全部学期", "All Semesters")
        }
    }
}

enum NotificationReminderScope: String, CaseIterable, Identifiable {
    case coursesAndEvents
    case coursesOnly
    case eventsOnly
    case none

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .coursesAndEvents:
            text.localized("课程和事件", "Courses & Events")
        case .coursesOnly:
            text.localized("仅课程", "Courses Only")
        case .eventsOnly:
            text.localized("仅事件", "Events Only")
        case .none:
            text.localized("都不提醒", "None")
        }
    }
}

enum NotificationRefreshInterval: Int, CaseIterable, Identifiable {
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60
    case threeHours = 180
    case sixHours = 360

    var id: Int { rawValue }

    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .fifteenMinutes:
            text.localized("每 15 分钟", "Every 15 min")
        case .thirtyMinutes:
            text.localized("每 30 分钟", "Every 30 min")
        case .oneHour:
            text.localized("每小时", "Hourly")
        case .threeHours:
            text.localized("每 3 小时", "Every 3 hr")
        case .sixHours:
            text.localized("每 6 小时", "Every 6 hr")
        }
    }
}

struct CalendarDateMarker: Codable, Identifiable, Equatable {
    var id: UUID
    var date: Date

    init(id: UUID = UUID(), date: Date) {
        self.id = id
        self.date = date
    }
}

struct ExamWeekRange: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String?
    var startsOn: Date
    var endsOn: Date
    var showsCourses: Bool

    init(id: UUID = UUID(), title: String? = nil, startsOn: Date, endsOn: Date, showsCourses: Bool = true) {
        self.id = id
        self.title = title
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.showsCourses = showsCourses
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case startsOn
        case endsOn
        case showsCourses
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        startsOn = try container.decode(Date.self, forKey: .startsOn)
        endsOn = try container.decode(Date.self, forKey: .endsOn)
        showsCourses = try container.decodeIfPresent(Bool.self, forKey: .showsCourses) ?? true
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let widgetDisplayTargetKey = "settings.widget.displayTarget"
    static let widgetShowsLocationKey = "settings.widget.showsLocation"
    static let widgetShowsInstructorKey = "settings.widget.showsInstructor"
    static let watchSyncScopeKey = "settings.watch.syncScope"

    @Published var language: AppLanguage {
        didSet {
            set(language.rawValue, forKey: Self.languageKey)
        }
    }

    @Published var scheduleDayViewport: ScheduleDayViewport {
        didSet { set(scheduleDayViewport.rawValue, forKey: Self.scheduleDayViewportKey) }
    }
    @Published var showsWeekends: Bool {
        didSet { set(showsWeekends, forKey: Self.showsWeekendsKey) }
    }
    @Published var scheduleStartHour: Int {
        didSet {
            if scheduleStartHour >= scheduleEndHour {
                scheduleEndHour = min(24, scheduleStartHour + 1)
            }
            set(scheduleStartHour, forKey: Self.scheduleStartHourKey)
        }
    }
    @Published var scheduleEndHour: Int {
        didSet {
            if scheduleEndHour <= scheduleStartHour {
                scheduleStartHour = max(0, scheduleEndHour - 1)
            }
            set(scheduleEndHour, forKey: Self.scheduleEndHourKey)
        }
    }
    @Published var initialScrollTarget: ScheduleInitialScrollTarget {
        didSet { set(initialScrollTarget.rawValue, forKey: Self.initialScrollTargetKey) }
    }
    @Published var weekStart: ScheduleWeekStart {
        didSet { set(weekStart.rawValue, forKey: Self.weekStartKey) }
    }

    @Published var courseReminderMinutes: Int {
        didSet { set(courseReminderMinutes, forKey: Self.courseReminderMinutesKey) }
    }
    @Published var notificationsEnabled: Bool {
        didSet { set(notificationsEnabled, forKey: Self.notificationsEnabledKey) }
    }
    @Published var notificationReminderScope: NotificationReminderScope {
        didSet { set(notificationReminderScope.rawValue, forKey: Self.notificationReminderScopeKey) }
    }
    @Published var notificationRefreshInterval: NotificationRefreshInterval {
        didSet { set(notificationRefreshInterval.rawValue, forKey: Self.notificationRefreshIntervalKey) }
    }
    @Published var customCourseReminderMinutes: Int {
        didSet { set(customCourseReminderMinutes, forKey: Self.customCourseReminderMinutesKey) }
    }
    @Published var eventReminderMinutes: Int {
        didSet { set(eventReminderMinutes, forKey: Self.eventReminderMinutesKey) }
    }
    @Published var quietHoursEnabled: Bool {
        didSet { set(quietHoursEnabled, forKey: Self.quietHoursEnabledKey) }
    }
    @Published var quietHoursStart: Date {
        didSet { setTime(quietHoursStart, forKey: Self.quietHoursStartKey) }
    }
    @Published var quietHoursEnd: Date {
        didSet { setTime(quietHoursEnd, forKey: Self.quietHoursEndKey) }
    }
    @Published var remindersOnlyCurrentSemester: Bool {
        didSet { set(remindersOnlyCurrentSemester, forKey: Self.remindersOnlyCurrentSemesterKey) }
    }

    @Published var widgetShowsNextCourse: Bool {
        didSet { set(widgetShowsNextCourse, forKey: Self.widgetShowsNextCourseKey) }
    }
    @Published var widgetShowsNextEvent: Bool {
        didSet { set(widgetShowsNextEvent, forKey: Self.widgetShowsNextEventKey) }
    }
    @Published var widgetShowsLocation: Bool {
        didSet { set(widgetShowsLocation, forKey: Self.widgetShowsLocationKey) }
    }
    @Published var widgetShowsInstructor: Bool {
        didSet { set(widgetShowsInstructor, forKey: Self.widgetShowsInstructorKey) }
    }
    @Published var widgetDurationEventAdvancePercentage: Int {
        didSet { set(min(100, max(0, widgetDurationEventAdvancePercentage)), forKey: Self.widgetDurationEventAdvancePercentageKey) }
    }
    @Published var widgetPointEventGraceMinutes: Int {
        didSet { set(max(0, widgetPointEventGraceMinutes), forKey: Self.widgetPointEventGraceMinutesKey) }
    }
    @Published var widgetOnlyShowsToday: Bool {
        didSet { set(widgetOnlyShowsToday, forKey: Self.widgetOnlyShowsTodayKey) }
    }
    @Published var lockScreenDetail: LockScreenDetail {
        didSet { set(lockScreenDetail.rawValue, forKey: LockScreenDetail.key) }
    }
    @Published var lockScreenShowsEvents: Bool {
        didSet { set(lockScreenShowsEvents, forKey: LockScreenDetail.showsEventsKey) }
    }
    @Published var alwaysOnTime: AlwaysOnStyle {
        didSet { set(alwaysOnTime.rawValue, forKey: AlwaysOnStyle.timeKey) }
    }
    @Published var alwaysOnName: AlwaysOnStyle {
        didSet { set(alwaysOnName.rawValue, forKey: AlwaysOnStyle.nameKey) }
    }
    @Published var alwaysOnLocation: AlwaysOnStyle {
        didSet { set(alwaysOnLocation.rawValue, forKey: AlwaysOnStyle.locationKey) }
    }
    @Published var watchSyncScope: WatchSyncScope {
        didSet { set(watchSyncScope.rawValue, forKey: Self.watchSyncScopeKey) }
    }

    @Published var holidayDates: [CalendarDateMarker] {
        didSet { setCodable(holidayDates, forKey: Self.holidayDatesKey) }
    }
    @Published var makeUpDates: [CalendarDateMarker] {
        didSet { setCodable(makeUpDates, forKey: Self.makeUpDatesKey) }
    }
    @Published var examWeeks: [ExamWeekRange] {
        didSet { setCodable(examWeeks, forKey: Self.examWeeksKey) }
    }
    @Published var syncCourseEventsToSystemCalendar: Bool {
        didSet { set(syncCourseEventsToSystemCalendar, forKey: Self.syncCourseEventsToSystemCalendarKey) }
    }

    @Published var appearanceMode: AppAppearanceMode {
        didSet { set(appearanceMode.rawValue, forKey: Self.appearanceModeKey) }
    }
    @Published var courseBlockDensity: CourseBlockDensity {
        didSet { set(courseBlockDensity.rawValue, forKey: Self.courseBlockDensityKey) }
    }
    @Published var usesColorBlindFriendlyPalette: Bool {
        didSet { set(usesColorBlindFriendlyPalette, forKey: Self.usesColorBlindFriendlyPaletteKey) }
    }
    @Published var courseBlockShowsInstructor: Bool {
        didSet { set(courseBlockShowsInstructor, forKey: Self.courseBlockShowsInstructorKey) }
    }
    @Published var courseBlockShowsLocation: Bool {
        didSet { set(courseBlockShowsLocation, forKey: Self.courseBlockShowsLocationKey) }
    }
    @Published var courseBlockShowsTimeRange: Bool {
        didSet { set(courseBlockShowsTimeRange, forKey: Self.courseBlockShowsTimeRangeKey) }
    }

    @Published var hidesCompletedEvents: Bool {
        didSet { set(hidesCompletedEvents, forKey: Self.hidesCompletedEventsKey) }
    }
    @Published var globallyShowsEventsInTimetable: Bool {
        didSet { set(globallyShowsEventsInTimetable, forKey: Self.globallyShowsEventsInTimetableKey) }
    }
    @Published var globallyShowsEventsInWidget: Bool {
        didSet { set(globallyShowsEventsInWidget, forKey: Self.globallyShowsEventsInWidgetKey) }
    }
    @Published var globallyShowsEventsOnWatch: Bool {
        didSet { set(globallyShowsEventsOnWatch, forKey: Self.globallyShowsEventsOnWatchKey) }
    }

    private static let languageKey = AppLanguage.key
    private static let scheduleDayViewportKey = "settings.schedule.dayViewport"
    private static let showsWeekendsKey = "settings.schedule.showsWeekends"
    private static let scheduleStartHourKey = "settings.schedule.startHour"
    private static let scheduleEndHourKey = "settings.schedule.endHour"
    private static let initialScrollTargetKey = "settings.schedule.initialScrollTarget"
    private static let weekStartKey = "settings.schedule.weekStart"
    private static let notificationsEnabledKey = "settings.notifications.enabled"
    private static let notificationReminderScopeKey = "settings.notifications.reminderScope"
    private static let notificationRefreshIntervalKey = "settings.notifications.refreshInterval"
    private static let courseReminderMinutesKey = "settings.notifications.courseReminderMinutes"
    private static let customCourseReminderMinutesKey = "settings.notifications.customCourseReminderMinutes"
    private static let eventReminderMinutesKey = "settings.notifications.eventReminderMinutes"
    private static let quietHoursEnabledKey = "settings.notifications.quietHoursEnabled"
    private static let quietHoursStartKey = "settings.notifications.quietHoursStart"
    private static let quietHoursEndKey = "settings.notifications.quietHoursEnd"
    private static let remindersOnlyCurrentSemesterKey = "settings.notifications.onlyCurrentSemester"
    private static let widgetShowsNextCourseKey = "settings.widget.showsNextCourse"
    private static let widgetShowsNextEventKey = "settings.widget.showsNextEvent"
    private static let widgetDurationEventAdvancePercentageKey = NextItemDisplayPolicy.durationProgressPercentageKey
    private static let widgetPointEventGraceMinutesKey = NextItemDisplayPolicy.pointEventGraceMinutesKey
    private static let widgetOnlyShowsTodayKey = NextItemDisplayPolicy.onlyShowsTodayKey
    private static let holidayDatesKey = "settings.calendar.holidayDates"
    private static let makeUpDatesKey = "settings.calendar.makeUpDates"
    private static let examWeeksKey = "settings.calendar.examWeeks"
    private static let syncCourseEventsToSystemCalendarKey = "settings.calendar.syncCourseEventsToSystemCalendar"
    private static let appearanceModeKey = "settings.appearance.mode"
    private static let courseBlockDensityKey = "settings.appearance.courseBlockDensity"
    private static let usesColorBlindFriendlyPaletteKey = "settings.appearance.colorBlindFriendly"
    private static let courseBlockShowsInstructorKey = "settings.appearance.courseBlockShowsInstructor"
    private static let courseBlockShowsLocationKey = "settings.appearance.courseBlockShowsLocation"
    private static let courseBlockShowsTimeRangeKey = "settings.appearance.courseBlockShowsTimeRange"
    private static let hidesCompletedEventsKey = "settings.events.hidesCompleted"
    private static let globallyShowsEventsInTimetableKey = "settings.events.globalTimetable"
    private static let globallyShowsEventsInWidgetKey = "settings.events.globalWidget"
    static let globallyShowsEventsOnWatchKey = "settings.events.globalWatch"

    // Calendar identifiers, OS permissions and drafts are device-local.
    private static let portableKeys: Set<String> = [
        widgetDisplayTargetKey, widgetShowsLocationKey, widgetShowsInstructorKey, watchSyncScopeKey,
        languageKey, scheduleDayViewportKey, showsWeekendsKey, scheduleStartHourKey, scheduleEndHourKey,
        initialScrollTargetKey, weekStartKey, notificationsEnabledKey, notificationReminderScopeKey,
        notificationRefreshIntervalKey, courseReminderMinutesKey, customCourseReminderMinutesKey,
        eventReminderMinutesKey, quietHoursEnabledKey, quietHoursStartKey, quietHoursEndKey,
        remindersOnlyCurrentSemesterKey, widgetShowsNextCourseKey, widgetShowsNextEventKey,
        widgetDurationEventAdvancePercentageKey, widgetPointEventGraceMinutesKey, widgetOnlyShowsTodayKey,
        LockScreenDetail.key, LockScreenDetail.showsEventsKey, AlwaysOnStyle.timeKey, AlwaysOnStyle.nameKey, AlwaysOnStyle.locationKey,
        holidayDatesKey, makeUpDatesKey, examWeeksKey, appearanceModeKey, courseBlockDensityKey,
        usesColorBlindFriendlyPaletteKey, courseBlockShowsInstructorKey, courseBlockShowsLocationKey,
        courseBlockShowsTimeRangeKey, hidesCompletedEventsKey, globallyShowsEventsInTimetableKey,
        globallyShowsEventsInWidgetKey, globallyShowsEventsOnWatchKey
    ]

    static func exportPreferences() throws -> Data {
        let values = UserDefaults.standard.dictionaryRepresentation().filter { portableKeys.contains($0.key) }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }

    static func validatedPreferences(_ data: Data) throws -> [String: Any] {
        guard let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              portableKeys.isSuperset(of: values.keys) else { throw StorageIssue.unsupported }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for (key, value) in values {
            switch key {
            case holidayDatesKey, makeUpDatesKey:
                guard let bytes = value as? Data else { throw StorageIssue.malformed }
                _ = try decoder.decode([CalendarDateMarker].self, from: bytes)
            case examWeeksKey:
                guard let bytes = value as? Data else { throw StorageIssue.malformed }
                _ = try decoder.decode([ExamWeekRange].self, from: bytes)
            default:
                guard value is String || (value as? Int).map({ (0...525600).contains($0) }) == true
                else { throw StorageIssue.malformed }
            }
        }
        let start = values[scheduleStartHourKey] as? Int ?? 8
        let end = values[scheduleEndHourKey] as? Int ?? 22
        guard (0..<24).contains(start), (1...24).contains(end), end > start else { throw StorageIssue.malformed }
        return values
    }

    static func applyPreferences(_ values: [String: Any], shared: UserDefaults) {
        for key in portableKeys {
            UserDefaults.standard.set(values[key], forKey: key)
            shared.set(values[key], forKey: key)
        }
    }

    private let defaults = UserDefaults.standard
    private let sharedDefaults = UserDefaults(suiteName: CourseStorage.defaultAppGroupIdentifier)

    init() {
        language = Self.loadEnum(Self.languageKey, defaultValue: .simplifiedChinese)
        scheduleDayViewport = Self.loadEnum(Self.scheduleDayViewportKey, defaultValue: .five)
        showsWeekends = Self.loadBool(Self.showsWeekendsKey, defaultValue: true)
        scheduleStartHour = Self.loadInt(Self.scheduleStartHourKey, defaultValue: 8)
        scheduleEndHour = Self.loadInt(Self.scheduleEndHourKey, defaultValue: 22)
        initialScrollTarget = Self.loadEnum(Self.initialScrollTargetKey, defaultValue: .defaultStart)
        weekStart = Self.loadEnum(Self.weekStartKey, defaultValue: .monday)
        notificationsEnabled = Self.loadBool(Self.notificationsEnabledKey, defaultValue: true)
        notificationReminderScope = Self.loadEnum(Self.notificationReminderScopeKey, defaultValue: .coursesAndEvents)
        notificationRefreshInterval = Self.loadEnum(Self.notificationRefreshIntervalKey, defaultValue: .oneHour)
        courseReminderMinutes = Self.loadInt(Self.courseReminderMinutesKey, defaultValue: 10)
        customCourseReminderMinutes = Self.loadInt(Self.customCourseReminderMinutesKey, defaultValue: 20)
        eventReminderMinutes = Self.loadInt(Self.eventReminderMinutesKey, defaultValue: 60)
        quietHoursEnabled = Self.loadBool(Self.quietHoursEnabledKey, defaultValue: false)
        quietHoursStart = Self.loadTime(Self.quietHoursStartKey, defaultHour: 22, defaultMinute: 0)
        quietHoursEnd = Self.loadTime(Self.quietHoursEndKey, defaultHour: 7, defaultMinute: 0)
        remindersOnlyCurrentSemester = Self.loadBool(Self.remindersOnlyCurrentSemesterKey, defaultValue: true)
        let legacyWidgetDisplayTarget = Self.loadEnum(Self.widgetDisplayTargetKey, defaultValue: WidgetDisplayTarget.nextCourse)
        widgetShowsNextCourse = Self.loadBool(Self.widgetShowsNextCourseKey, defaultValue: legacyWidgetDisplayTarget == .nextCourse)
        widgetShowsNextEvent = Self.loadBool(Self.widgetShowsNextEventKey, defaultValue: legacyWidgetDisplayTarget == .nextEvent)
        widgetShowsLocation = Self.loadBool(Self.widgetShowsLocationKey, defaultValue: true)
        widgetShowsInstructor = Self.loadBool(Self.widgetShowsInstructorKey, defaultValue: true)
        widgetDurationEventAdvancePercentage = Self.loadInt(Self.widgetDurationEventAdvancePercentageKey, defaultValue: NextItemDisplayPolicy.defaultDurationProgressPercentage)
        widgetPointEventGraceMinutes = Self.loadInt(Self.widgetPointEventGraceMinutesKey, defaultValue: NextItemDisplayPolicy.defaultPointEventGraceMinutes)
        widgetOnlyShowsToday = Self.loadBool(Self.widgetOnlyShowsTodayKey, defaultValue: NextItemDisplayPolicy.defaultOnlyShowsToday)
        lockScreenDetail = Self.loadEnum(LockScreenDetail.key, defaultValue: LockScreenDetail.defaultValue)
        lockScreenShowsEvents = Self.loadBool(LockScreenDetail.showsEventsKey, defaultValue: LockScreenDetail.defaultShowsEvents)
        alwaysOnTime = Self.loadEnum(AlwaysOnStyle.timeKey, defaultValue: .show)
        alwaysOnName = Self.loadEnum(AlwaysOnStyle.nameKey, defaultValue: .show)
        alwaysOnLocation = Self.loadEnum(AlwaysOnStyle.locationKey, defaultValue: .show)
        watchSyncScope = Self.loadEnum(Self.watchSyncScopeKey, defaultValue: .currentSemester)
        holidayDates = Self.loadCodable(Self.holidayDatesKey, defaultValue: [])
        makeUpDates = Self.loadCodable(Self.makeUpDatesKey, defaultValue: [])
        examWeeks = Self.loadCodable(Self.examWeeksKey, defaultValue: [])
        syncCourseEventsToSystemCalendar = Self.loadBool(Self.syncCourseEventsToSystemCalendarKey, defaultValue: false)
        appearanceMode = Self.loadEnum(Self.appearanceModeKey, defaultValue: .system)
        courseBlockDensity = Self.loadEnum(Self.courseBlockDensityKey, defaultValue: .comfortable)
        usesColorBlindFriendlyPalette = Self.loadBool(Self.usesColorBlindFriendlyPaletteKey, defaultValue: false)
        courseBlockShowsInstructor = Self.loadBool(Self.courseBlockShowsInstructorKey, defaultValue: false)
        courseBlockShowsLocation = Self.loadBool(Self.courseBlockShowsLocationKey, defaultValue: true)
        courseBlockShowsTimeRange = Self.loadBool(Self.courseBlockShowsTimeRangeKey, defaultValue: true)
        hidesCompletedEvents = Self.loadBool(Self.hidesCompletedEventsKey, defaultValue: true)
        globallyShowsEventsInTimetable = Self.loadBool(Self.globallyShowsEventsInTimetableKey, defaultValue: true)
        globallyShowsEventsInWidget = Self.loadBool(Self.globallyShowsEventsInWidgetKey, defaultValue: true)
        globallyShowsEventsOnWatch = Self.loadBool(Self.globallyShowsEventsOnWatchKey, defaultValue: true)
    }

    var text: AppText {
        AppText(language: language)
    }

    var notificationScheduleToken: String {
        [
            language.rawValue,
            "\(courseReminderMinutes)",
            "\(eventReminderMinutes)",
            "\(quietHoursEnabled)",
            "\(Calendar.current.component(.hour, from: quietHoursStart))",
            "\(Calendar.current.component(.minute, from: quietHoursStart))",
            "\(Calendar.current.component(.hour, from: quietHoursEnd))",
            "\(Calendar.current.component(.minute, from: quietHoursEnd))",
            "\(remindersOnlyCurrentSemester)",
            "\(notificationsEnabled)",
            "\(notificationReminderScope.rawValue)",
            "\(notificationRefreshInterval.rawValue)"
        ].joined(separator: "|")
    }

    func resetToDefaults() {
        language = .simplifiedChinese
        scheduleDayViewport = .five
        showsWeekends = true
        scheduleStartHour = 8
        scheduleEndHour = 22
        initialScrollTarget = .defaultStart
        weekStart = .monday
        notificationsEnabled = true
        notificationReminderScope = .coursesAndEvents
        notificationRefreshInterval = .oneHour
        courseReminderMinutes = 10
        customCourseReminderMinutes = 20
        eventReminderMinutes = 60
        quietHoursEnabled = false
        quietHoursStart = Self.defaultTime(hour: 22, minute: 0)
        quietHoursEnd = Self.defaultTime(hour: 7, minute: 0)
        remindersOnlyCurrentSemester = true
        widgetShowsNextCourse = true
        widgetShowsNextEvent = false
        widgetShowsLocation = true
        widgetShowsInstructor = true
        widgetDurationEventAdvancePercentage = NextItemDisplayPolicy.defaultDurationProgressPercentage
        widgetPointEventGraceMinutes = NextItemDisplayPolicy.defaultPointEventGraceMinutes
        widgetOnlyShowsToday = NextItemDisplayPolicy.defaultOnlyShowsToday
        lockScreenDetail = LockScreenDetail.defaultValue
        lockScreenShowsEvents = LockScreenDetail.defaultShowsEvents
        alwaysOnTime = .show
        alwaysOnName = .show
        alwaysOnLocation = .show
        watchSyncScope = .currentSemester
        appearanceMode = .system
        courseBlockDensity = .comfortable
        usesColorBlindFriendlyPalette = false
        courseBlockShowsInstructor = false
        courseBlockShowsLocation = true
        courseBlockShowsTimeRange = true
        hidesCompletedEvents = true
        globallyShowsEventsInTimetable = true
        globallyShowsEventsInWidget = true
        globallyShowsEventsOnWatch = true
    }

    private func set(_ value: Any, forKey key: String) {
        defaults.set(value, forKey: key)
        sharedDefaults?.set(value, forKey: key)
    }

    private func setCodable<T: Encodable>(_ value: T, forKey key: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key)
        sharedDefaults?.set(data, forKey: key)
    }

    private func setTime(_ date: Date, forKey key: String) {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        set(minutes, forKey: key)
    }

    private static func loadEnum<T>(_ key: String, defaultValue: T) -> T where T: RawRepresentable {
        let defaults = UserDefaults.standard
        if let value = defaults.object(forKey: key) as? T.RawValue,
           let typedValue = T(rawValue: value) {
            return typedValue
        }
        return defaultValue
    }

    private static func loadBool(_ key: String, defaultValue: Bool) -> Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: key) as? Bool ?? defaultValue
    }

    private static func loadInt(_ key: String, defaultValue: Int) -> Int {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: key) as? Int ?? defaultValue
    }

    private static func loadCodable<T: Decodable>(_ key: String, defaultValue: T) -> T {
        let defaults = UserDefaults.standard
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = defaults.data(forKey: key),
              let value = try? decoder.decode(T.self, from: data)
        else { return defaultValue }
        return value
    }

    private static func loadTime(_ key: String, defaultHour: Int, defaultMinute: Int) -> Date {
        let minutes = UserDefaults.standard.object(forKey: key) as? Int
        return defaultTime(
            hour: (minutes ?? (defaultHour * 60 + defaultMinute)) / 60,
            minute: (minutes ?? defaultMinute) % 60
        )
    }

    private static func defaultTime(hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        return Calendar.current.date(from: components) ?? Date()
    }
}

struct AppText {
    let language: AppLanguage

    var locale: Locale { language.locale }

    var scheduleTab: String { localized("课表", "Schedule") }
    var coursesTab: String { localized("课程", "Courses") }
    var eventsTab: String { localized("事件", "Events") }
    var settingsTab: String { localized("设置", "Settings") }
    var settingsTitle: String { localized("设置", "Settings") }
    var languageSection: String { localized("语言", "Language") }
    var languagePickerTitle: String { localized("界面语言", "App Language") }
    var languageFooter: String { localized("切换后会更新提醒和小组件，Apple Watch 会在同步后更新。", "Reminders and widgets follow your language. Apple Watch updates on the next sync.") }

    var previousWeekAccessibility: String { localized("查看上一周", "Previous week") }
    var chooseWeekAccessibility: String { localized("选择周", "Choose week") }
    var nextWeekAccessibility: String { localized("查看下一周", "Next week") }
    var thisWeekSchedule: String { localized("本周课表", "This Week") }
    var previousWeekSchedule: String { localized("上周课表", "Previous Week") }
    var nextWeekSchedule: String { localized("下周课表", "Next Week") }
    var selectWeekTitle: String { localized("选择周", "Select Week") }
    var datePickerTitle: String { localized("日期", "Date") }
    var todayButton: String { localized("今天", "Today") }
    var doneButton: String { localized("完成", "Done") }
    var extraClassBadge: String { localized("额外加课", "Extra Class") }
    var editAction: String { localized("编辑", "Edit") }
    var hideCourseFromScheduleAction: String { localized("从课表隐藏", "Hide from Schedule") }
    var markEventCompletedAction: String { localized("标记为完成", "Mark Completed") }
    var markEventPendingAction: String { localized("标记为未完成", "Mark Pending") }
    var discardChangesAlertTitle: String { localized("放弃更改？", "Discard Changes?") }
    var discardChangesMessage: String { localized("未保存的更改会丢失。", "Your unsaved changes will be lost.") }
    var discardChangesButton: String { localized("放弃更改", "Discard Changes") }

    var courseManagementTitle: String { localized("课程管理", "Course Management") }
    var addSemesterLabel: String { localized("添加学期", "Add Semester") }
    var addCourseLabel: String { localized("添加课程", "Add Course") }
    var deleteSemesterAlertTitle: String { localized("删除学期？", "Delete Semester?") }
    var deleteButton: String { localized("删除", "Delete") }
    var cancelButton: String { localized("取消", "Cancel") }
    var saveButton: String { localized("保存", "Save") }
    var courseNotFoundTitle: String { localized("找不到课程", "Course Not Found") }
    var courseNotFoundDescription: String { localized("这门课程可能已经被删除。", "This course may have been deleted.") }
    var replacementClassesSection: String { localized("调补课", "Schedule Changes") }
    var cannotSetReplacementTitle: String { localized("还不能设置调补课", "Schedule Changes Unavailable") }
    var cannotSetReplacementDescription: String { localized("先添加至少一门课程。", "Add at least one course first.") }
    var addReplacementClassLabel: String { localized("添加调补课", "Add Schedule Change") }
    var noReplacementClasses: String { localized("暂无额外加课或临时取消", "No extra classes or cancellations") }
    var semesterSection: String { localized("学期", "Semester") }
    var noSemestersTitle: String { localized("还没有学期", "No Semesters Yet") }
    var noSemestersDescription: String { localized("先创建一个学期，再添加课程。", "Create a semester first, then add courses.") }
    var currentSemesterPicker: String { localized("当前查看", "Viewing") }
    var shownInScheduleLabel: String { localized("课表显示", "Shown in Schedule") }
    var setAsScheduleButton: String { localized("设为课表", "Use in Schedule") }
    var deleteSemesterLabel: String { localized("删除学期", "Delete Semester") }
    var coursesSection: String { localized("课程", "Courses") }
    var noCoursesTitle: String { localized("还没有课程", "No Courses Yet") }
    var noCoursesDescription: String { localized("添加课程后，它们会显示在本周课表和小组件里。", "Added courses will appear in this week's schedule and widgets.") }
    var unknownSemesterTitle: String { localized("未知学期", "Unknown Semester") }
    var noLocationText: String { localized("未设置地点", "No location set") }
    var showCourseToggle: String { localized("显示", "Show") }
    var deletedCourseText: String { localized("已删除课程", "Deleted Course") }

    var replacementTypeSection: String { localized("类型", "Type") }
    var replacementTypePicker: String { localized("类型", "Type") }
    var coursePickerTitle: String { localized("课程", "Course") }
    var classTimePickerTitle: String { localized("上课时间", "Class Time") }
    var locationPlaceholderUseCourse: String { localized("地点（留空则使用课程地点）", "Location (blank uses course location)") }
    var extraClassFooter: String { localized("额外加课需要落在所选课程和学期的有效日期内。", "Extra classes must be within the selected course and semester dates.") }
    var cancellationSection: String { localized("临时取消", "Cancellation") }
    var noRegularTimes: String { localized("这门课程还没有常规授课时间。", "This course has no regular class times yet.") }
    var originalClassTimePicker: String { localized("原授课时间", "Original Class Time") }
    var deleteReplacementClassLabel: String { localized("删除调补课", "Delete Schedule Change") }
    var newReplacementClassTitle: String { localized("新调补课", "New Schedule Change") }
    var editReplacementClassTitle: String { localized("编辑调补课", "Edit Schedule Change") }
    var deleteReplacementClassAlertTitle: String { localized("删除调补课？", "Delete Schedule Change?") }
    var deleteReplacementClassMessage: String { localized("删除后课表会恢复为常规安排。", "After deletion, the schedule returns to its regular arrangement.") }
    var previousMonthAccessibility: String { localized("上个月", "Previous month") }
    var nextMonthAccessibility: String { localized("下个月", "Next month") }
    var validCancellationDatesHint: String { localized("只有该授课时间实际有课的日期可以选择。", "Only dates with this class time can be selected.") }
    var semesterNamePlaceholder: String { localized("学期名称", "Semester Name") }
    var startDateTitle: String { localized("开始日期", "Start Date") }
    var endDateTitle: String { localized("结束日期", "End Date") }
    var newSemesterTitle: String { localized("新学期", "New Semester") }
    var editSemesterTitle: String { localized("编辑学期", "Edit Semester") }
    var semesterInfoSection: String { localized("学期信息", "Semester Info") }
    var semesterScheduleSection: String { localized("课表显示", "Schedule Display") }
    var activeSemesterToggle: String { localized("设为当前课表", "Use as Current Schedule") }

    var basicInfoSection: String { localized("基本信息", "Basic Info") }
    var courseNamePlaceholder: String { localized("课程名称", "Course Name") }
    var locationPlaceholder: String { localized("地点", "Location") }
    var instructorPlaceholder: String { localized("授课教师", "Instructor") }
    var showInScheduleToggle: String { localized("在课表中显示", "Show in Schedule") }
    var courseDurationSection: String { localized("课程持续时间", "Course Duration") }
    var courseDurationFooter: String { localized("新课程默认使用所在学期的开始和结束日期。", "New courses use the semester start and end dates by default.") }
    var colorSection: String { localized("颜色", "Color") }
    var customColorPicker: String { localized("自选颜色", "Custom Color") }
    var classTimesSection: String { localized("授课时间", "Class Times") }
    var addClassTimeLabel: String { localized("添加授课时间", "Add Class Time") }
    var deleteCourseLabel: String { localized("删除课程", "Delete Course") }
    var newCourseTitle: String { localized("新课程", "New Course") }
    var editCourseTitle: String { localized("编辑课程", "Edit Course") }
    var deleteCourseAlertTitle: String { localized("删除课程？", "Delete Course?") }
    var deleteCourseMessage: String { localized("删除后无法恢复。", "This cannot be undone.") }
    var weekdayPickerTitle: String { localized("星期", "Weekday") }
    var startTimeTitle: String { localized("开始时间", "Start Time") }
    var weekRulePickerTitle: String { localized("上课周数", "Week Rule") }
    var everyWeekOption: String { localized("每周", "Every Week") }
    var oddWeeksOption: String { localized("单周", "Odd Weeks") }
    var evenWeeksOption: String { localized("双周", "Even Weeks") }
    var customWeeksOption: String { localized("指定周", "Custom") }
    var customWeeksPlaceholder: String { localized("例如 1-4,6,8-10", "e.g. 1-4,6,8-10") }
    var customWeeksFooter: String { localized("输入学期周数，可用逗号和范围。", "Enter semester week numbers with commas and ranges.") }

    var eventManagementTitle: String { localized("事件", "Events") }
    var addEventCategoryLabel: String { localized("添加种类", "Add Type") }
    var eventCategoriesSection: String { localized("事件种类", "Event Types") }
    var noEventCategoriesTitle: String { localized("还没有事件种类", "No Event Types Yet") }
    var noEventCategoriesDescription: String { localized("先添加考试、作业等种类，再在种类里添加事件。", "Add types such as exams or assignments, then add events inside them.") }
    var addEventToCategoryPrefix: String { localized("添加", "Add") }
    var noEventsInCategory: String { localized("暂无事件", "No events yet") }
    var eventTitlePlaceholder: String { localized("事件名称", "Event Name") }
    var eventTimePickerTitle: String { localized("时间", "Time") }
    var eventTimeModePickerTitle: String { localized("时间类型", "Time Type") }
    var eventPointTimeOption: String { localized("时间点", "Point") }
    var eventDurationTimeOption: String { localized("持续时间", "Duration") }
    var eventStartTimePickerTitle: String { localized("开始", "Starts") }
    var eventEndTimePickerTitle: String { localized("结束", "Ends") }
    var linkedCoursePickerTitle: String { localized("关联课程", "Linked Course") }
    var noLinkedCourseTitle: String { localized("不关联课程", "No linked course") }
    var eventNotesPlaceholder: String { localized("备注", "Notes") }
    var eventCompletedToggle: String { localized("已完成", "Completed") }
    var eventTypePickerTitle: String { localized("事件种类", "Event Type") }
    var newEventTitle: String { localized("新事件", "New Event") }
    var editEventTitle: String { localized("编辑事件", "Edit Event") }
    var deleteEventLabel: String { localized("删除事件", "Delete Event") }
    var deleteEventAlertTitle: String { localized("删除事件？", "Delete Event?") }
    var deleteEventMessage: String { localized("删除后无法恢复。", "This cannot be undone.") }
    var eventCategoryNamePlaceholder: String { localized("种类名称", "Type Name") }
    var eventIconSection: String { localized("图标", "Icon") }
    var newEventCategoryTitle: String { localized("新事件种类", "New Event Type") }
    var editEventCategoryTitle: String { localized("事件设置", "Event Settings") }
    var deleteEventCategoryLabel: String { localized("删除事件种类", "Delete Event Type") }
    var deleteEventCategoryAlertTitle: String { localized("删除事件种类？", "Delete Event Type?") }
    var deleteEventCategoryMessage: String { localized("这个种类和其中的事件都会被删除。", "This type and all its events will be deleted.") }
    var completedEventAccessibility: String { localized("已完成事件", "Completed event") }
    var pendingEventAccessibility: String { localized("未完成事件", "Pending event") }
    var eventDisplaySection: String { localized("显示位置", "Visibility") }
    var showEventsInTimetableToggle: String { localized("在课表中显示", "Show in Timetable") }
    var showEventsInWidgetToggle: String { localized("在小组件显示", "Show in Widget") }
    var showEventsOnWatchToggle: String { localized("在 iWatch 端显示", "Show on iWatch") }
    var historicalEventsSection: String { localized("历史事件", "Past Events") }
    var noHistoricalEvents: String { localized("暂无历史事件", "No completed events") }
    var pointEventBadge: String { localized("时间点", "Point") }
    var eventBadge: String { localized("事件", "Event") }

    func weekScheduleTitle(for offset: Int, weekRangeText: String) -> String {
        switch offset {
        case 0:
            thisWeekSchedule
        case -1:
            previousWeekSchedule
        case 1:
            nextWeekSchedule
        default:
            localized("\(weekRangeText)课表", "\(weekRangeText) Schedule")
        }
    }

    func deleteSemesterMessage(_ title: String) -> String {
        localized("“\(title)”和其中的课程都会被删除，且无法恢复。", "\"\(title)\" and all its courses will be deleted. This cannot be undone.")
    }

    func editCourseAccessibility(_ courseName: String) -> String {
        localized("编辑\(courseName)", "Edit \(courseName)")
    }

    func editEventAccessibility(_ eventTitle: String) -> String {
        localized("编辑\(eventTitle)", "Edit \(eventTitle)")
    }

    func durationMinutes(_ minutes: Int) -> String {
        localized("持续 \(minutes) 分钟", "\(minutes) min")
    }

    func occurrenceTitle(weekday: Weekday, time: String, durationMinutes: Int) -> String {
        "\(weekday.fullTitle(language: language)) \(time) · \(self.durationMinutes(durationMinutes))"
    }

    func dateRange(_ start: Date, _ end: Date, zone: TimeZone = .autoupdatingCurrent) -> String {
        var format = Date.FormatStyle.dateTime.year().month(.abbreviated).day().locale(locale)
        format.timeZone = zone
        return "\(start.formatted(format)) – \(end.formatted(format))"
    }

    func city(for zone: TimeZone) -> String {
        var format = Date.FormatStyle.dateTime.timeZone(.exemplarLocation).locale(locale)
        format.timeZone = zone
        return Date().formatted(format)
    }

    func weekRange(_ firstDay: Date, _ lastDay: Date) -> String {
        "\(shortDate(firstDay))-\(shortDate(lastDay))"
    }

    func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().locale(locale))
    }

    func abbreviatedDate(_ date: Date) -> String {
        date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
    }

    func abbreviatedDateTime(_ date: Date) -> String {
        date.formatted(.dateTime.year().month(.abbreviated).day().hour().minute().locale(locale))
    }

    func longDate(_ date: Date, zone: TimeZone = .autoupdatingCurrent) -> String {
        var format = Date.FormatStyle.dateTime.year().month(.wide).day().locale(locale)
        format.timeZone = zone
        return date.formatted(format)
    }

    func monthTitle(_ date: Date, zone: TimeZone = .autoupdatingCurrent) -> String {
        var format = Date.FormatStyle.dateTime.year().month(.wide).locale(locale)
        format.timeZone = zone
        return date.formatted(format)
    }

    func localized(_ chinese: String, _ english: String) -> String {
        language.localized(chinese, english)
    }
}

extension Weekday {
    func shortTitle(language: AppLanguage) -> String {
        switch language {
        case .simplifiedChinese:
            shortTitle
        case .english:
            switch self {
            case .monday: "Mon"
            case .tuesday: "Tue"
            case .wednesday: "Wed"
            case .thursday: "Thu"
            case .friday: "Fri"
            case .saturday: "Sat"
            case .sunday: "Sun"
            }
        }
    }

    func fullTitle(language: AppLanguage) -> String {
        switch language {
        case .simplifiedChinese:
            fullTitle
        case .english:
            switch self {
            case .monday: "Monday"
            case .tuesday: "Tuesday"
            case .wednesday: "Wednesday"
            case .thursday: "Thursday"
            case .friday: "Friday"
            case .saturday: "Saturday"
            case .sunday: "Sunday"
            }
        }
    }
}

extension ReplacementClassKind {
    func title(language: AppLanguage) -> String {
        switch language {
        case .simplifiedChinese:
            title
        case .english:
            switch self {
            case .extra: "Extra Class"
            case .cancellation: "Cancellation"
            }
        }
    }
}

extension WeekPattern {
    func title(language: AppLanguage) -> String {
        let text = AppText(language: language)
        return switch self {
        case .everyWeek:
            text.everyWeekOption
        case .oddWeeks:
            text.oddWeeksOption
        case .evenWeeks:
            text.evenWeeksOption
        case .custom:
            text.customWeeksOption
        }
    }
}
