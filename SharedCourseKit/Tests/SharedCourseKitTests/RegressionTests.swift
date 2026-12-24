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

private let header = "\u{FEFF}course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes\r\n"

@Test func csvImportIsRepeatableAndBounded() {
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

@Test func csvWithoutCourseCodesKeepsNamesTeachersAndPunctuationDistinct() {
    let time = ",08:30,10:00,90,Lab,everyWeek,,,,\n"
    let csv = header + ",C,T,monday" + time + ",C++,T,monday" + time
        + "__MISSING__, C++ , T ,tuesday" + time + ",C++,Other,monday" + time
        + "C,Swift,T,monday" + time
    let preview = CourseImportParser.parse(csv, semester: term)
    #expect(preview.canImport)
    #expect(preview.courses.map(\.name) == ["C", "C++", "C++", "Swift"])
    #expect(preview.courses.map(\.occurrences.count) == [1, 2, 1, 1])
    let conflict = header + "id,C,T,monday" + time + "id,C++,T,tuesday" + time
    #expect(CourseImportParser.parse(conflict, semester: term).errors.first?.line == 3)
}

@Test func csvReportsPhysicalLinesIncludingBlanksAndQuotedNewlines() {
    let csv = header + "\r\n \n\r\nbad\n,M,T,monday,08:00,09:00,60,\"A\r\nB\",everyWeek,,,,\nwrong"
    let result = CourseImportParser.parse(csv, semester: term)
    #expect(result.errors.compactMap(\.line) == [5, 8])
    #expect(result.courses.first?.location == "A\r\nB")
    #expect(CourseImportParser.parse("\n\nbad", semester: term).errors.first?.line == 3)
    #expect(CourseImportParser.parse(header + "\n\"unclosed\nline", semester: term).errors.first?.line == 3)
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
    #expect(legacy?.language == .simplifiedChinese)
}

@Test func watchPacketIsCompactAndKeepsPhoneDataAndDeliveryOrderIntact() throws {
    let other = Semester(title: "Other", startsOn: day(1), endsOn: day(12))
    let today = course(.monday, 8, 0, 50)
    let prior = Course(semesterID: other.id, name: "Prior", location: "Hall")
    let category = EventCategory(name: "Exam", isVisibleOnWatch: true)
    let hidden = EventCategory(name: "Private", isVisibleOnWatch: false)
    let events = [
        CourseEvent(categoryID: category.id, courseID: prior.id, title: "Current", happensAt: day(0), notes: "Private text"),
        CourseEvent(categoryID: category.id, title: "Completed", happensAt: day(1), isCompleted: true),
        CourseEvent(categoryID: hidden.id, title: "Hidden", happensAt: day(1)),
        CourseEvent(categoryID: category.id, semesterID: other.id, title: "Other", happensAt: day(1))
    ]
    let source = CourseCatalog(semesters: [term, other], courses: [today, prior], eventCategories: [category, hidden], events: events)
    let packet = try WatchSnapshot(catalog: source, currentSemesterOnly: true, showsEvents: true,
                                   revision: 19, policy: .defaultValue, language: .english)
    #expect(!packet.data.contains(0x0A))
    #expect(!String(decoding: packet.data, as: UTF8.self).contains("Private text"))
    let copy = try CourseStorage.decodeCatalog(from: packet.data)
    try copy.validate(checkReferences: true)
    #expect(copy.courses == [today])
    #expect(copy.events.map(\.title) == ["Current"])
    #expect(copy.events.first?.courseID == nil)
    #expect(source.events[0].notes == "Private text")
    #expect(source.events[0].courseID == prior.id)

    var file = packet.metadata
    #expect(WatchSnapshot(message: file) == nil)
    file[CourseStorage.catalogTransferDataKey] = packet.data
    let fromFile = try #require(WatchSnapshot(message: file))
    #expect(fromFile.language == .english)
    #expect(!fromFile.shouldAccept(after: 20))
    let all = try WatchSnapshot(catalog: source, currentSemesterOnly: false, showsEvents: false,
                                revision: 20, policy: .defaultValue, language: .english)
    let noEvents = try CourseStorage.decodeCatalog(from: all.data)
    #expect(noEvents.events.isEmpty)
    #expect(noEvents.courses == source.courses)
}

@Test func widgetTimelineFollowsDisplayRulesThroughMidnight() {
    let category = EventCategory(name: "Exam", isVisibleInWidget: true, isVisibleOnWatch: true)
    let point = CourseEvent(categoryID: category.id, title: "Late", happensAt: day(0, 23, 50))
    let catalog = CourseCatalog(semesters: [term], courses: [course(.monday, 9, 0, 60), course(.tuesday, 9, 0, 60)],
                                eventCategories: [category], events: [point])
    let policy = NextItemDisplayPolicy(durationProgressPercentage: 50, pointEventGraceMinutes: 20)
    let start = day(0, 8)
    let plan = CourseSchedule.widgetTimeline(from: start, catalog: catalog, calendar: utc, surface: .widget, policy: policy)
    #expect(plan.changes.map(\.date) == [start, day(0, 9, 30), day(1), day(1, 9, 30)])
    #expect(plan.refresh == day(1))
    for change in plan.changes {
        let expected = CourseSchedule.nextCourse(after: change.date, catalog: catalog, calendar: utc,
                                                 eventVisibilitySurface: .widget, displayPolicy: policy)
        #expect(change.item?.id == expected?.id)
    }
    let watch = CourseSchedule.widgetTimeline(from: start, catalog: catalog, calendar: utc, surface: .watch,
                                              policy: policy, includeEvents: false)
    #expect(watch.changes.map(\.date) == [start, day(0, 9), day(0, 9, 30), day(1), day(1, 9), day(1, 9, 30)])
    #expect(watch.changes[2].item == nil)
    let events = CourseSchedule.widgetTimeline(from: start, catalog: catalog, calendar: utc, surface: .widget,
                                               policy: .init(pointEventGraceMinutes: 20, onlyShowsToday: false),
                                               includeCourses: false)
    #expect(events.changes.map(\.date) == [start, day(1, 0, 10)])
    #expect(events.changes.last?.item == nil)
}

@Test func countdownAddsChangesBeforeAndAtTheStart() {
    let lead: TimeInterval = 3600
    let catalog = CourseCatalog(semesters: [term], courses: [course(.monday, 9, 0, 60), course(.monday, 10, 0, 60)])
    let policy = NextItemDisplayPolicy(durationProgressPercentage: 50)
    func plan(from start: Date) -> [CourseSchedule.DisplayChange] {
        CourseSchedule.widgetTimeline(from: start, catalog: catalog, calendar: utc, surface: .widget,
                                      policy: policy, countdownLead: lead).changes
    }
    func phases(_ changes: [CourseSchedule.DisplayChange]) -> [CourseSchedule.DisplayPhase?] {
        changes.map { change in
            change.item.map { CourseSchedule.displayPhase(of: $0, at: change.date, countdownLead: lead) }
        }
    }
    // The second class is already inside its last hour when it takes over at 9:30.
    let early = plan(from: day(0, 7))
    #expect(early.map(\.date) == [day(0, 7), day(0, 8), day(0, 9), day(0, 9, 30), day(0, 10), day(0, 10, 30), day(1)])
    #expect(phases(early) == [.upcoming, .soon, .started, .soon, .started, nil, nil])
    // A refresh that lands on or inside the countdown must not repeat it.
    #expect(phases(Array(plan(from: day(0, 8)).prefix(2))) == [.soon, .started])
    #expect(plan(from: day(0, 8, 20)).prefix(2).map(\.date) == [day(0, 8, 20), day(0, 9)])
}

@Test func countdownRunsThroughClassesAndBreaks() {
    let lead: TimeInterval = 3600
    let morning = course(.monday, 9, 0, 60)
    let extra = ReplacementClass(semesterID: term.id, courseID: morning.id, kind: .extra,
                                 startsAt: day(0, 10, 30), durationMinutes: 60, location: "Lab")
    let category = EventCategory(name: "Exam", isVisibleInWidget: true)
    let due = CourseEvent(categoryID: category.id, title: "Due", happensAt: day(0, 14))
    func plan(from start: Date, _ extras: [ReplacementClass], events: Bool = true)
        -> (changes: [CourseSchedule.CountdownChange], refresh: Date) {
        let catalog = CourseCatalog(semesters: [term], courses: [morning], replacementClasses: extras,
                                    eventCategories: [category], events: [due])
        return CourseSchedule.countdownTimeline(from: start, catalog: catalog, calendar: utc, surface: .widget,
                                                includeEvents: events, firstLead: lead)
    }
    let full = plan(from: day(0, 7), [extra])
    #expect(full.changes.map(\.date) == [day(0, 7), day(0, 8), day(0, 9), day(0, 10), day(0, 10, 30), day(0, 11, 30), day(0, 14)])
    #expect(full.changes.map(\.span) == [
        nil,
        DateInterval(start: day(0, 8), end: day(0, 9)),
        DateInterval(start: day(0, 9), end: day(0, 10)),
        DateInterval(start: day(0, 10), end: day(0, 10, 30)),
        DateInterval(start: day(0, 10, 30), end: day(0, 11, 30)),
        DateInterval(start: day(0, 11, 30), end: day(0, 14)),
        nil
    ])
    #expect(full.changes.last?.item == nil)
    #expect(full.refresh == day(1))
    // A refresh in the middle keeps the original span, even for an extra class or a break.
    #expect(plan(from: day(0, 11), [extra]).changes.first?.span == DateInterval(start: day(0, 10, 30), end: day(0, 11, 30)))
    #expect(plan(from: day(0, 13), [extra]).changes.first?.span == DateInterval(start: day(0, 11, 30), end: day(0, 14)))
    // Hidden events are not counted down to.
    #expect(plan(from: day(0, 13), [extra], events: false).changes.map(\.item) == [nil])
    // An overlapping extra class takes over when it begins.
    var overlap = extra
    overlap.startsAt = day(0, 9, 30)
    #expect(plan(from: day(0, 9), [overlap], events: false).changes.map(\.date) == [day(0, 9), day(0, 9, 30), day(0, 10, 30)])
}

@Test func widgetPreviewDoesNotDependOnTheSampleSemester() {
    let preview = SampleCourseData.preview(language: .english, on: day(400, 22), calendar: utc)
    #expect(preview.item.startDate == day(400, 8, 30))
    #expect(CourseSchedule.displayPhase(of: preview.item, at: preview.date, countdownLead: 3600) == .upcoming)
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

@Test func calendarCleanupKeepsFinishedItemsUntilExplicitRemoval() {
    let now = day(0, 10)
    let point = CourseEvent(categoryID: UUID(), title: "Due", happensAt: day(0, 9, 45))
    #expect(point.effectiveEndDate == day(0, 9, 45))
    #expect(point.displayEndDate == day(0, 10, 15))
    let ends = ["past": day(-1), "ended": now, "ongoing": point.displayEndDate, "future": day(1)]
    #expect(CalendarSyncCleanup.keepHistory.idsToRemove(unmatchedEndDates: ends, now: now) == ["ongoing", "future"])
    #expect(CalendarSyncCleanup.removeAll.idsToRemove(unmatchedEndDates: ends, now: now) == Set(ends.keys))
}
