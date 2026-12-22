import Foundation

public enum Weekday: Int, Codable, CaseIterable, Identifiable, Sendable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    case sunday = 1

    public static let allCases: [Weekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
    ]

    public var id: Int { rawValue }

    public var shortTitle: String {
        switch self {
        case .monday: "周一"
        case .tuesday: "周二"
        case .wednesday: "周三"
        case .thursday: "周四"
        case .friday: "周五"
        case .saturday: "周六"
        case .sunday: "周日"
        }
    }

    public var fullTitle: String {
        switch self {
        case .monday: "星期一"
        case .tuesday: "星期二"
        case .wednesday: "星期三"
        case .thursday: "星期四"
        case .friday: "星期五"
        case .saturday: "星期六"
        case .sunday: "星期日"
        }
    }
}

public struct Semester: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var startsOn: Date
    public var endsOn: Date
    public var isActive: Bool
    /// Absent in legacy catalogs. Nil retains device time and seven-day weeks from the first day.
    public var timeZoneIdentifier: String?
    public var firstWeekday: Weekday?

    public init(
        id: UUID = UUID(),
        title: String,
        startsOn: Date,
        endsOn: Date,
        isActive: Bool = false,
        timeZoneIdentifier: String? = nil,
        firstWeekday: Weekday? = nil
    ) {
        self.id = id
        self.title = title
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.isActive = isActive
        self.timeZoneIdentifier = timeZoneIdentifier
        self.firstWeekday = firstWeekday
    }

    public func schoolCalendar(using base: Calendar = .autoupdatingCurrent) -> Calendar {
        guard let timeZoneIdentifier, let zone = TimeZone(identifier: timeZoneIdentifier) else { return base }
        var calendar = base
        calendar.timeZone = zone
        return calendar
    }
}

public enum WeekPattern: String, Codable, CaseIterable, Identifiable, Sendable {
    case everyWeek
    case oddWeeks
    case evenWeeks
    case custom

    public var id: String { rawValue }
}

public struct CourseOccurrence: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var weekday: Weekday
    public var startHour: Int
    public var startMinute: Int
    public var durationMinutes: Int
    public var location: String
    public var weekPattern: WeekPattern
    public var weekNumbers: [Int]
    public var startPeriod: Int?
    public var endPeriod: Int?

    public init(
        id: UUID = UUID(),
        weekday: Weekday,
        startHour: Int,
        startMinute: Int = 0,
        durationMinutes: Int,
        location: String = "",
        weekPattern: WeekPattern = .everyWeek,
        weekNumbers: [Int] = [],
        startPeriod: Int? = nil,
        endPeriod: Int? = nil
    ) {
        self.id = id
        self.weekday = weekday
        self.startHour = startHour
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.location = location
        self.weekPattern = weekPattern
        self.weekNumbers = Self.normalizedWeekNumbers(weekNumbers)
        self.startPeriod = startPeriod
        self.endPeriod = endPeriod
    }

    enum CodingKeys: String, CodingKey {
        case id
        case weekday
        case startHour
        case startMinute
        case durationMinutes
        case location
        case weekPattern
        case weekNumbers
        case startPeriod
        case endPeriod
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        weekday = try container.decode(Weekday.self, forKey: .weekday)
        startHour = try container.decode(Int.self, forKey: .startHour)
        startMinute = try container.decodeIfPresent(Int.self, forKey: .startMinute) ?? 0
        durationMinutes = try container.decode(Int.self, forKey: .durationMinutes)
        location = try container.decodeIfPresent(String.self, forKey: .location) ?? ""
        weekPattern = try container.decodeIfPresent(WeekPattern.self, forKey: .weekPattern) ?? .everyWeek
        weekNumbers = Self.normalizedWeekNumbers(try container.decodeIfPresent([Int].self, forKey: .weekNumbers) ?? [])
        startPeriod = try container.decodeIfPresent(Int.self, forKey: .startPeriod)
        endPeriod = try container.decodeIfPresent(Int.self, forKey: .endPeriod)
    }

    private static func normalizedWeekNumbers(_ weekNumbers: [Int]) -> [Int] {
        Array(Set(weekNumbers.filter { $0 > 0 })).sorted()
    }
}

public enum ReplacementClassKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case extra
    case cancellation

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .extra: "额外加课"
        case .cancellation: "临时取消"
        }
    }
}

public struct ReplacementClass: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var semesterID: UUID
    public var courseID: UUID
    public var kind: ReplacementClassKind
    public var occurrenceID: UUID?
    public var startsAt: Date
    public var durationMinutes: Int
    public var location: String

    public init(
        id: UUID = UUID(),
        semesterID: UUID,
        courseID: UUID,
        kind: ReplacementClassKind,
        occurrenceID: UUID? = nil,
        startsAt: Date,
        durationMinutes: Int,
        location: String = ""
    ) {
        self.id = id
        self.semesterID = semesterID
        self.courseID = courseID
        self.kind = kind
        self.occurrenceID = occurrenceID
        self.startsAt = startsAt
        self.durationMinutes = durationMinutes
        self.location = location
    }
}

public struct EventCategory: Codable, Identifiable, Equatable, Sendable {
    public static let defaultExamID = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
    public static let defaultAssignmentID = UUID(uuidString: "00000000-0000-0000-0000-000000000102")!

    public static var defaultCategories: [EventCategory] {
        [
            EventCategory(id: defaultExamID, name: "考试", colorHex: "#EB5757", symbolName: "doc.text.magnifyingglass"),
            EventCategory(id: defaultAssignmentID, name: "作业", colorHex: "#F2994A", symbolName: "square.and.pencil")
        ]
    }

    public var id: UUID
    public var name: String
    public var colorHex: String
    public var symbolName: String
    public var isVisibleInTimetable: Bool
    public var isVisibleInWidget: Bool
    public var isVisibleOnWatch: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        colorHex: String = "#2F80ED",
        symbolName: String = "calendar.badge.clock",
        isVisibleInTimetable: Bool = false,
        isVisibleInWidget: Bool = false,
        isVisibleOnWatch: Bool = false
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.symbolName = symbolName
        self.isVisibleInTimetable = isVisibleInTimetable
        self.isVisibleInWidget = isVisibleInWidget
        self.isVisibleOnWatch = isVisibleOnWatch
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case colorHex
        case symbolName
        case isVisibleInTimetable
        case isVisibleInWidget
        case isVisibleOnWatch
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex) ?? "#2F80ED"
        symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName) ?? "calendar.badge.clock"
        isVisibleInTimetable = try container.decodeIfPresent(Bool.self, forKey: .isVisibleInTimetable) ?? false
        isVisibleInWidget = try container.decodeIfPresent(Bool.self, forKey: .isVisibleInWidget) ?? false
        isVisibleOnWatch = try container.decodeIfPresent(Bool.self, forKey: .isVisibleOnWatch) ?? false
    }
}

public struct CourseEvent: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var categoryID: UUID
    public var semesterID: UUID?
    public var courseID: UUID?
    public var title: String
    public var happensAt: Date
    public var endsAt: Date?
    public var location: String
    public var notes: String
    public var isCompleted: Bool

    public init(
        id: UUID = UUID(),
        categoryID: UUID,
        semesterID: UUID? = nil,
        courseID: UUID? = nil,
        title: String,
        happensAt: Date,
        endsAt: Date? = nil,
        location: String = "",
        notes: String = "",
        isCompleted: Bool = false
    ) {
        self.id = id
        self.categoryID = categoryID
        self.semesterID = semesterID
        self.courseID = courseID
        self.title = title
        self.happensAt = happensAt
        self.endsAt = endsAt
        self.location = location
        self.notes = notes
        self.isCompleted = isCompleted
    }

    enum CodingKeys: String, CodingKey {
        case id
        case categoryID
        case semesterID
        case courseID
        case title
        case happensAt
        case endsAt
        case location
        case notes
        case isCompleted
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        categoryID = try container.decode(UUID.self, forKey: .categoryID)
        semesterID = try container.decodeIfPresent(UUID.self, forKey: .semesterID)
        courseID = try container.decodeIfPresent(UUID.self, forKey: .courseID)
        title = try container.decode(String.self, forKey: .title)
        happensAt = try container.decode(Date.self, forKey: .happensAt)
        endsAt = try container.decodeIfPresent(Date.self, forKey: .endsAt)
        location = try container.decodeIfPresent(String.self, forKey: .location) ?? ""
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
    }

    public var effectiveEndDate: Date {
        guard let endsAt, endsAt > happensAt else { return happensAt }
        return endsAt
    }

    /// A point event occupies the same half-hour block in the timetable and in EventKit.
    public var displayEndDate: Date {
        effectiveEndDate > happensAt ? effectiveEndDate : happensAt.addingTimeInterval(30 * 60)
    }
}

public struct Course: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var semesterID: UUID
    public var name: String
    public var location: String
    public var instructor: String
    public var colorHex: String
    public var startsOn: Date?
    public var endsOn: Date?
    public var isVisibleInSchedule: Bool
    public var occurrences: [CourseOccurrence]

    public init(
        id: UUID = UUID(),
        semesterID: UUID,
        name: String,
        location: String,
        instructor: String = "",
        colorHex: String = "#2F80ED",
        startsOn: Date? = nil,
        endsOn: Date? = nil,
        isVisibleInSchedule: Bool = true,
        occurrences: [CourseOccurrence] = []
    ) {
        self.id = id
        self.semesterID = semesterID
        self.name = name
        self.location = location
        self.instructor = instructor
        self.colorHex = colorHex
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.isVisibleInSchedule = isVisibleInSchedule
        self.occurrences = occurrences
    }

    enum CodingKeys: String, CodingKey {
        case id
        case semesterID
        case name
        case location
        case instructor
        case colorHex
        case startsOn
        case endsOn
        case isVisibleInSchedule
        case occurrences
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        semesterID = try container.decode(UUID.self, forKey: .semesterID)
        name = try container.decode(String.self, forKey: .name)
        location = try container.decode(String.self, forKey: .location)
        instructor = try container.decodeIfPresent(String.self, forKey: .instructor) ?? ""
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex) ?? "#2F80ED"
        startsOn = try container.decodeIfPresent(Date.self, forKey: .startsOn)
        endsOn = try container.decodeIfPresent(Date.self, forKey: .endsOn)
        isVisibleInSchedule = try container.decodeIfPresent(Bool.self, forKey: .isVisibleInSchedule) ?? true
        occurrences = try container.decodeIfPresent([CourseOccurrence].self, forKey: .occurrences) ?? []
    }
}

public struct CourseCatalog: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public let schemaVersion: Int
    public var semesters: [Semester]
    public var courses: [Course]
    public var replacementClasses: [ReplacementClass]
    public var eventCategories: [EventCategory]
    public var events: [CourseEvent]

    public init(
        semesters: [Semester] = [],
        courses: [Course] = [],
        replacementClasses: [ReplacementClass] = [],
        eventCategories: [EventCategory] = EventCategory.defaultCategories,
        events: [CourseEvent] = []
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.semesters = semesters
        self.courses = courses
        self.replacementClasses = replacementClasses
        self.eventCategories = eventCategories
        self.events = events
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case semesters
        case courses
        case replacementClasses
        case eventCategories
        case events
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Original v1 files had no version. Reject future schemas before decoding their fields.
        schemaVersion = container.contains(.schemaVersion) ? try container.decode(Int.self, forKey: .schemaVersion) : 1
        guard schemaVersion == Self.currentSchemaVersion else { throw StorageIssue.unsupported }
        semesters = try container.decode([Semester].self, forKey: .semesters)
        courses = try container.decode([Course].self, forKey: .courses)
        replacementClasses = try container.decodeIfPresent([ReplacementClass].self, forKey: .replacementClasses) ?? []
        eventCategories = try container.decodeIfPresent([EventCategory].self, forKey: .eventCategories) ?? EventCategory.defaultCategories
        events = try container.decodeIfPresent([CourseEvent].self, forKey: .events) ?? []
    }

    public var activeSemester: Semester? {
        semesters.first(where: \.isActive) ?? semesters.first
    }

    public var visibleCoursesForActiveSemester: [Course] {
        guard let activeSemester else { return [] }
        return courses
            .filter { $0.semesterID == activeSemester.id && $0.isVisibleInSchedule }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public var replacementClassesForActiveSemester: [ReplacementClass] {
        guard let activeSemester else { return [] }
        return replacementClasses
            .filter { $0.semesterID == activeSemester.id }
            .sorted { $0.startsAt < $1.startsAt }
    }
}

public enum ScheduledCourseInstanceSource: Equatable, Sendable {
    case recurring
    case replacement(ReplacementClass)
    case event(CourseEvent, EventCategory)
}

public struct ScheduledCourseInstance: Identifiable, Equatable, Sendable {
    public var id: String
    public var course: Course
    public var occurrence: CourseOccurrence
    public var startDate: Date
    public var endDate: Date
    public var source: ScheduledCourseInstanceSource

    public init(
        course: Course,
        occurrence: CourseOccurrence,
        startDate: Date,
        endDate: Date,
        source: ScheduledCourseInstanceSource = .recurring
    ) {
        switch source {
        case .recurring:
            self.id = "\(course.id.uuidString)-\(occurrence.id.uuidString)-\(startDate.timeIntervalSince1970)"
        case .replacement(let replacementClass):
            self.id = "\(course.id.uuidString)-\(replacementClass.id.uuidString)"
        case .event(let event, _):
            self.id = "event-\(event.id.uuidString)"
        }
        self.course = course
        self.occurrence = occurrence
        self.startDate = startDate
        self.endDate = endDate
        self.source = source
    }
}
