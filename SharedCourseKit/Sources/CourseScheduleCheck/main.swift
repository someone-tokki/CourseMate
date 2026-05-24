import Foundation
import SharedCourseKit

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        fputs("Check failed: \(message)\n", stderr)
        exit(1)
    }
}

func date(_ value: String) -> Date {
    guard let date = ISO8601DateFormatter().date(from: value) else {
        fputs("Invalid date fixture: \(value)\n", stderr)
        exit(1)
    }
    return date
}

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 0)!
calendar.firstWeekday = Weekday.monday.rawValue

let semester = Semester(
    id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
    title: "Test",
    startsOn: date("2026-05-01T00:00:00Z"),
    endsOn: date("2026-06-01T00:00:00Z"),
    isActive: true
)

let hidden = Course(
    semesterID: semester.id,
    name: "Hidden",
    location: "A",
    isVisibleInSchedule: false,
    occurrences: [
        CourseOccurrence(weekday: .monday, startHour: 8, durationMinutes: 60)
    ]
)

let visible = Course(
    semesterID: semester.id,
    name: "Visible",
    location: "B",
    occurrences: [
        CourseOccurrence(weekday: .monday, startHour: 9, durationMinutes: 60)
    ]
)

let catalog = CourseCatalog(semesters: [semester], courses: [hidden, visible])
let next = CourseSchedule.nextCourse(
    after: date("2026-05-18T07:30:00Z"),
    catalog: catalog,
    calendar: calendar
)

expect(next?.course.name == "Visible", "hidden courses should not be returned as next course")

let sortedCourse = Course(
    semesterID: semester.id,
    name: "Sorted",
    location: "Room",
    occurrences: [
        CourseOccurrence(weekday: .wednesday, startHour: 10, durationMinutes: 60),
        CourseOccurrence(weekday: .monday, startHour: 8, durationMinutes: 60)
    ]
)

let instances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(semesters: [semester], courses: [sortedCourse]),
    calendar: calendar
)

expect(instances.map(\.occurrence.weekday) == [.monday, .wednesday], "week instances should be sorted by start date")

let todayOnlyCourse = Course(
    semesterID: semester.id,
    name: "Today Only",
    location: "Room",
    occurrences: [
        CourseOccurrence(weekday: .monday, startHour: 8, durationMinutes: 60),
        CourseOccurrence(weekday: .monday, startHour: 15, durationMinutes: 60)
    ]
)

let allTodayInstances = CourseSchedule.coursesToday(
    on: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(semesters: [semester], courses: [todayOnlyCourse]),
    calendar: calendar
)

expect(
    allTodayInstances.map(\.startDate) == [
        date("2026-05-18T08:00:00Z"),
        date("2026-05-18T15:00:00Z")
    ],
    "today instances should include both past and upcoming items for the selected day"
)

let remainingTodayInstances = CourseSchedule.remainingCoursesToday(
    after: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(semesters: [semester], courses: [todayOnlyCourse]),
    calendar: calendar
)

expect(
    remainingTodayInstances.map(\.startDate) == [
        date("2026-05-18T15:00:00Z")
    ],
    "remaining today instances should exclude items that already ended"
)

let splitRoomCourse = Course(
    semesterID: semester.id,
    name: "Split Room",
    location: "Default Room",
    occurrences: [
        CourseOccurrence(weekday: .monday, startHour: 8, durationMinutes: 60, location: "Lab 1"),
        CourseOccurrence(weekday: .wednesday, startHour: 8, durationMinutes: 60, location: "Lecture Hall")
    ]
)

let splitRoomInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(semesters: [semester], courses: [splitRoomCourse]),
    calendar: calendar
)

expect(splitRoomInstances.map(\.course.location) == ["Lab 1", "Lecture Hall"], "recurring classes should use their occurrence-specific locations")

let weekRuleCourse = Course(
    semesterID: semester.id,
    name: "Week Rules",
    location: "Room",
    occurrences: [
        CourseOccurrence(weekday: .monday, startHour: 8, durationMinutes: 60, weekPattern: .evenWeeks),
        CourseOccurrence(weekday: .monday, startHour: 9, durationMinutes: 60, weekPattern: .oddWeeks),
        CourseOccurrence(weekday: .monday, startHour: 10, durationMinutes: 60, weekPattern: .custom, weekNumbers: [3])
    ]
)

let weekRuleOddInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(semesters: [semester], courses: [weekRuleCourse]),
    calendar: calendar
)

expect(
    weekRuleOddInstances.map(\.startDate) == [
        date("2026-05-18T09:00:00Z"),
        date("2026-05-18T10:00:00Z")
    ],
    "odd and custom week rules should be included only in matching semester weeks"
)

let weekRuleEvenInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-11T12:00:00Z"),
    catalog: CourseCatalog(semesters: [semester], courses: [weekRuleCourse]),
    calendar: calendar
)

expect(
    weekRuleEvenInstances.map(\.startDate) == [
        date("2026-05-11T08:00:00Z")
    ],
    "even week rules should be included only in even semester weeks"
)

let shortCourse = Course(
    semesterID: semester.id,
    name: "Short Course",
    location: "Room",
    startsOn: date("2026-05-20T00:00:00Z"),
    endsOn: date("2026-05-22T00:00:00Z"),
    occurrences: [
        CourseOccurrence(weekday: .monday, startHour: 8, durationMinutes: 60),
        CourseOccurrence(weekday: .wednesday, startHour: 8, durationMinutes: 60)
    ]
)

let shortCourseInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(semesters: [semester], courses: [shortCourse]),
    calendar: calendar
)

expect(shortCourseInstances.map(\.startDate) == [
    date("2026-05-20T08:00:00Z")
], "course-specific date ranges should limit recurring classes")

let extraOutsideCourseRange = ReplacementClass(
    semesterID: semester.id,
    courseID: shortCourse.id,
    kind: .extra,
    startsAt: date("2026-05-23T10:00:00Z"),
    durationMinutes: 60
)

let shortCourseWithOutsideExtra = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(
        semesters: [semester],
        courses: [shortCourse],
        replacementClasses: [extraOutsideCourseRange]
    ),
    calendar: calendar
)

expect(shortCourseWithOutsideExtra.map(\.startDate) == [
    date("2026-05-20T08:00:00Z")
], "extra classes outside course-specific date ranges should be ignored")

let cancellation = ReplacementClass(
    semesterID: semester.id,
    courseID: sortedCourse.id,
    kind: .cancellation,
    occurrenceID: sortedCourse.occurrences[1].id,
    startsAt: date("2026-05-18T08:00:00Z"),
    durationMinutes: 60
)

let extraClass = ReplacementClass(
    semesterID: semester.id,
    courseID: sortedCourse.id,
    kind: .extra,
    startsAt: date("2026-05-19T11:00:00Z"),
    durationMinutes: 75,
    location: "Replacement Room"
)

let adjustedInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(
        semesters: [semester],
        courses: [sortedCourse],
        replacementClasses: [cancellation, extraClass]
    ),
    calendar: calendar
)

expect(adjustedInstances.map(\.startDate) == [
    date("2026-05-19T11:00:00Z"),
    date("2026-05-20T10:00:00Z")
], "cancellations should remove one regular class and extra classes should be inserted")
expect(adjustedInstances.first?.course.location == "Replacement Room", "extra classes should use their replacement location")

let visibleEventCategory = EventCategory(
    name: "Assignment",
    isVisibleInTimetable: true,
    isVisibleInWidget: true,
    isVisibleOnWatch: true
)

let latePointEvent = CourseEvent(
    categoryID: visibleEventCategory.id,
    semesterID: semester.id,
    title: "Late Point Event",
    happensAt: date("2026-05-22T23:59:00Z")
)

let eventInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(
        semesters: [semester],
        eventCategories: [visibleEventCategory],
        events: [latePointEvent]
    ),
    calendar: calendar
)

expect(eventInstances.count == 1, "point events near midnight should be returned for the timetable")
expect(eventInstances[0].startDate == latePointEvent.happensAt, "point event start time should be preserved")
expect(eventInstances[0].endDate > latePointEvent.happensAt, "point events should receive a display duration")

var completedPointEvent = latePointEvent
completedPointEvent.isCompleted = true
let completedEventInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(
        semesters: [semester],
        eventCategories: [visibleEventCategory],
        events: [completedPointEvent]
    ),
    calendar: calendar
)

expect(completedEventInstances.isEmpty, "completed events should not be returned for the timetable")

let visibleCompletedEventInstances = CourseSchedule.instances(
    inWeekContaining: date("2026-05-18T12:00:00Z"),
    catalog: CourseCatalog(
        semesters: [semester],
        eventCategories: [visibleEventCategory],
        events: [completedPointEvent]
    ),
    calendar: calendar,
    includeCompletedEvents: true
)

expect(visibleCompletedEventInstances.count == 1, "completed events should be returned when explicitly included")

let nextAfterCancelled = CourseSchedule.nextCourse(
    after: date("2026-05-18T07:30:00Z"),
    catalog: CourseCatalog(
        semesters: [semester],
        courses: [sortedCourse],
        replacementClasses: [cancellation]
    ),
    calendar: calendar
)

expect(nextAfterCancelled?.startDate == date("2026-05-20T10:00:00Z"), "next course should continue searching after a cancellation")

print("CourseScheduleCheck passed")
