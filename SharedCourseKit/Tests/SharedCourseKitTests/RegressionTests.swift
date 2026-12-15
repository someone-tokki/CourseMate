import Foundation
import Testing
@testable import SharedCourseKit

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    c.firstWeekday = 2
    return c
}()

private func day(_ offset: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: 7 + offset, hour: hour, minute: minute))!
}

private let term = Semester(title: "Winter", startsOn: day(-1, 20), endsOn: day(4, 1), isActive: true)

private func course(_ weekday: Weekday, _ hour: Int, _ minute: Int, _ duration: Int) -> Course {
    Course(semesterID: term.id, name: "Course", location: "",
           occurrences: [CourseOccurrence(weekday: weekday, startHour: hour, startMinute: minute, durationMinutes: duration)])
}

@Test func datesAreInclusiveAndMidnightDoesNotLoseClasses() {
    let items = [course(.sunday, 8, 0, 60), course(.sunday, 23, 45, 90), course(.friday, 16, 0, 60)]
    let catalog = CourseCatalog(semesters: [term], courses: items)
    #expect(CourseSchedule.coursesToday(on: day(-1), catalog: catalog, calendar: utc).count == 2)
    let monday = CourseSchedule.coursesToday(on: day(0), catalog: catalog, calendar: utc)
    #expect(monday.map(\.startDate) == [day(-1, 23, 45)])
    #expect(CourseSchedule.coursesToday(on: day(4), catalog: catalog, calendar: utc).count == 1)
    #expect(CourseSchedule.coursesToday(on: day(6), catalog: catalog, calendar: utc).isEmpty)
}

@Test func cancellationSurvivesChangedTimeButOnlyAffectsOneSlot() {
    var item = course(.monday, 10, 0, 60)
    item.occurrences.append(CourseOccurrence(weekday: .monday, startHour: 12, durationMinutes: 60))
    let cancelled = ReplacementClass(semesterID: term.id, courseID: item.id, kind: .cancellation,
                                     occurrenceID: item.occurrences[0].id, startsAt: day(0, 9), durationMinutes: 60)
    let catalog = CourseCatalog(semesters: [term], courses: [item], replacementClasses: [cancelled])
    #expect(CourseSchedule.coursesToday(on: day(0), catalog: catalog, calendar: utc).map(\.startDate) == [day(0, 12)])
}

@Test func pointGraceUsesPolicyEvenWithoutSemester() {
    let category = EventCategory(name: "Test", isVisibleInWidget: true)
    let event = CourseEvent(categoryID: category.id, title: "Point", happensAt: day(0, 10))
    let catalog = CourseCatalog(eventCategories: [category], events: [event])
    func next(_ minute: Int) -> ScheduledCourseInstance? {
        CourseSchedule.nextCourse(after: day(0, 10, minute), catalog: catalog, calendar: utc,
                                  eventVisibilitySurface: .widget, displayPolicy: .init(pointEventGraceMinutes: 60))
    }
    #expect(next(59)?.startDate == event.happensAt)
    #expect(next(60) == nil)
}

@Test func daySlicesNeverWrapIntoNextSunday() {
    let category = EventCategory(name: "Test", isVisibleInTimetable: true)
    let event = CourseEvent(categoryID: category.id, title: "Overnight", happensAt: day(-1, 23, 30), endsAt: day(0, 9, 30))
    let catalog = CourseCatalog(eventCategories: [category], events: [event])
    let instances = CourseSchedule.instances(inWeekContaining: day(0), catalog: catalog, calendar: utc)
    let week = TimetableWeek(days: (0..<7).map { day($0) }, instances: instances, hours: 8...20, calendar: utc)
    #expect(week.firstHour == 0)
    #expect(week.blocks(dayWidth: 48, hourHeight: 72).map(\.column) == [0])
}

@Test func denseCardsHaveDisjointTapTargets() {
    let items = (0..<3).map { _ in course(.monday, 8, 30, 60) } + [
        course(.tuesday, 8, 30, 60), course(.wednesday, 10, 0, 5), course(.wednesday, 10, 5, 5),
        course(.thursday, 23, 55, 5), course(.thursday, 23, 50, 5)
    ]
    let instances = CourseSchedule.instances(inWeekContaining: day(0), catalog: CourseCatalog(semesters: [term], courses: items), calendar: utc)
    let week = TimetableWeek(days: (0..<5).map { day($0) }, instances: instances, hours: 8...22, calendar: utc)
    for width: CGFloat in [48, 67.6, 125, 200] {
        for height: CGFloat in [58, 72] {
            let blocks = week.blocks(dayWidth: width, hourHeight: height)
            #expect(blocks.flatMap(\.items).count == items.count)
            for (index, block) in blocks.enumerated() {
                #expect(block.frame.minX >= CGFloat(block.column) * width)
                #expect(block.frame.maxX <= CGFloat(block.column + 1) * width)
                #expect(block.frame.height >= 44)
                for other in blocks.dropFirst(index + 1) {
                    #expect(block.frame.intersection(other.frame).isEmpty)
                }
            }
        }
    }
}

@Test func csvImportIsRepeatableAndBounded() {
    let header = "\u{FEFF}course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes\r\n"
    let row = "one,Math,T,monday,08:30,10:00,90,\"A, 1\",custom,1-16,1,2,\r\n"
    let first = CourseImportParser.parse(header + row + row, semester: term)
    #expect(first.canImport)
    #expect(first.courses.first?.occurrences.count == 1)
    #expect(first.courses.first?.location == "A, 1")
    #expect(!first.warnings.isEmpty)
    let second = CourseImportParser.parse(header + row, semester: term, existing: first.courses)
    #expect(second.courses.isEmpty && second.errors.isEmpty)
    for bad in ["0", "-1", "15", "1500", "NaN"] {
        #expect(!CourseImportParser.parse(header + row.replacingOccurrences(of: ",90,", with: ",\(bad),"), semester: term).canImport)
    }
    #expect(CourseImportParser.parseWeekNumbers("1-9223372036854775807").isEmpty)
    #expect(CourseImportParser.parseWeekNumbers("1-3，5周") == [1, 2, 3, 5])
}

@Test func watchRejectsStaleMessages() {
    let current = WatchSnapshot(data: Data([1]), revision: 15, policy: .init(pointEventGraceMinutes: 60))
    let packet = WatchSnapshot(message: current.message)
    #expect(packet?.shouldAccept(after: 14) == true)
    #expect(packet?.shouldAccept(after: 16) == false)
    #expect(packet?.shouldAccept(after: 15) == false)
    #expect(packet?.policy.pointEventGraceMinutes == 60)
    let legacy = WatchSnapshot(message: [CourseStorage.catalogTransferDataKey: Data([1])])
    #expect(legacy?.shouldAccept(after: 0) == true)
    #expect(legacy?.shouldAccept(after: 15) == false)
}

@Test func remindersAndCalendarShareOnlyTheRequestedClasses() {
    let otherTerm = Semester(title: "Other", startsOn: day(0), endsOn: day(2))
    let current = course(.monday, 8, 0, 45)
    var other = course(.tuesday, 9, 0, 60)
    other.semesterID = otherTerm.id
    let extra = ReplacementClass(semesterID: otherTerm.id, courseID: other.id, kind: .extra,
                                 startsAt: day(0, 12), durationMinutes: 30, location: "Lab")
    let category = EventCategory(name: "Exam", isVisibleInTimetable: true)
    let event = CourseEvent(categoryID: category.id, title: "Exam", happensAt: day(0, 15))
    let catalog = CourseCatalog(semesters: [term, otherTerm], courses: [current, other],
                                replacementClasses: [extra], eventCategories: [category], events: [event])
    func classes(_ onlyCurrent: Bool) -> [ScheduledCourseInstance] {
        CourseSchedule.classInstances(in: DateInterval(start: day(0), end: day(3)), catalog: catalog,
                                      calendar: utc, onlyCurrentSemester: onlyCurrent)
    }
    #expect(classes(true).map(\.course.id) == [current.id])
    let all = classes(false)
    #expect(all.map(\.startDate).sorted() == [day(0, 8), day(0, 12), day(1, 9)])
    #expect(all.first { $0.startDate == day(0, 12) }?.course.location == "Lab")
}
