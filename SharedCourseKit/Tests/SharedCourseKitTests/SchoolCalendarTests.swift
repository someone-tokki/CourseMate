import Foundation
import Testing
@testable import SharedCourseKit

private func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private let shanghai = calendar("Asia/Shanghai")

private func september(_ day: Int, hour: Int = 0) -> Date {
    shanghai.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour))!
}

@Test(arguments: ["Asia/Shanghai", "Asia/Tokyo", "Europe/London", "America/New_York"])
func schoolWeeksStayFixedAcrossDeviceTimeZones(_ zone: String) throws {
    let device = calendar(zone)
    let term = Semester(title: "Autumn", startsOn: september(7), endsOn: september(34),
                        timeZoneIdentifier: shanghai.timeZone.identifier, firstWeekday: .monday)
    let session = CourseOccurrence(weekday: .sunday, startHour: 9, durationMinutes: 60, weekPattern: .oddWeeks)
    let course = Course(semesterID: term.id, name: "Math", location: "Lab", startsOn: term.startsOn, endsOn: term.endsOn,
                        occurrences: [session])
    let catalog = CourseCatalog(semesters: [term], courses: [course])
    let backup = CatalogBackup(data: try CourseStorage.encodedCatalogData(catalog))
    let watch = try WatchSnapshot(catalog: catalog, currentSemesterOnly: true, showsEvents: true, revision: 1,
                                   policy: .defaultValue, language: .english)
    let range = DateInterval(start: september(5), end: september(36))
    let expected = [september(13, hour: 9), september(27, hour: 9)]
    for copy in [try backup.validatedCatalog(), try CourseStorage.decodeCatalog(from: watch.data)] {
        let items = CourseSchedule.classInstances(in: range, catalog: copy, calendar: device, onlyCurrentSemester: true)
        #expect(items.map(\.startDate) == expected)
        #expect(CourseSchedule.nextCourse(after: september(7), catalog: copy, calendar: device)?.startDate == expected[0])
        #expect(CourseSchedule.coursesToday(on: expected[0], catalog: copy, calendar: device).first?.startDate == expected[0])
    }
    var cancelled = catalog
    cancelled.replacementClasses = [ReplacementClass(semesterID: term.id, courseID: course.id, kind: .cancellation,
                                                     occurrenceID: session.id, startsAt: september(13, hour: 17),
                                                     durationMinutes: 60)]
    #expect(CourseSchedule.instances(in: range, catalog: cancelled, calendar: device).map(\.startDate) == [expected[1]])
}

@Test func weekPreviewAndScheduleUseTheSameAnchorWithoutShiftingOldSemesters() throws {
    var term = Semester(title: "Wednesday", startsOn: september(9, hour: 19), endsOn: september(23))
    let old = try CourseStorage.encodedCatalogData(CourseCatalog(semesters: [term]))
    #expect(!String(decoding: old, as: UTF8.self).contains("timeZoneIdentifier"))
    let legacy = try #require(try CourseStorage.decodeCatalog(from: old).activeSemester)
    #expect(CourseSchedule.weekNumber(for: september(14), semester: legacy, calendar: shanghai) == 1)
    #expect(CourseSchedule.weekNumber(for: september(16), semester: legacy, calendar: shanghai) == 2)

    term.firstWeekday = .monday
    term.timeZoneIdentifier = shanghai.timeZone.identifier
    #expect(CourseSchedule.weekNumber(for: september(7), semester: term) == nil)
    #expect(CourseSchedule.weekNumber(for: september(9), semester: term) == 1)
    #expect(CourseSchedule.weekNumber(for: september(14), semester: term) == 2)
    let preview = CourseSchedule.firstThreeWeeks(of: term)
    #expect(preview.map(\.start) == [september(9), september(14), september(21)])
    #expect(preview.map(\.end) == [september(14), september(21), september(24)])
    let session = CourseOccurrence(weekday: .monday, startHour: 8, durationMinutes: 40, weekPattern: .evenWeeks)
    let course = Course(semesterID: term.id, name: "Even", location: "", occurrences: [session])
    let result = CourseSchedule.instances(in: DateInterval(start: september(1), end: september(30)),
                                          catalog: CourseCatalog(semesters: [term], courses: [course]))
    #expect(result.map(\.startDate) == [september(14, hour: 8)])
    term.firstWeekday = .sunday
    #expect(CourseSchedule.firstThreeWeeks(of: term)[1].start == september(13))
}

@Test func springForwardKeepsTheSchoolClockAndCalendarWeek() {
    let school = calendar("America/New_York")
    func march(_ day: Int, hour: Int = 0) -> Date {
        school.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }
    let term = Semester(title: "Spring", startsOn: march(1), endsOn: march(15),
                        timeZoneIdentifier: school.timeZone.identifier)
    let session = CourseOccurrence(weekday: .sunday, startHour: 9, durationMinutes: 60)
    let course = Course(semesterID: term.id, name: "Weekly", location: "", occurrences: [session])
    let result = CourseSchedule.instances(in: DateInterval(start: march(1), end: march(16)),
                                          catalog: CourseCatalog(semesters: [term], courses: [course]), calendar: shanghai)
    #expect(result.map(\.startDate) == [march(1, hour: 9), march(8, hour: 9), march(15, hour: 9)])
    #expect(result.compactMap { CourseSchedule.weekNumber(for: $0.startDate, semester: term, calendar: shanghai) } == [1, 2, 3])
}
