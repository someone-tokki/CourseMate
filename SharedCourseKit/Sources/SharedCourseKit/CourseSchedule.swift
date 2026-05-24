import Foundation

public enum CourseSchedule {
    public enum EventVisibilitySurface: Sendable {
        case timetable
        case widget
        case watch
    }

    public static func weekInterval(containing date: Date, calendar: Calendar = .autoupdatingCurrent) -> DateInterval {
        let calendar = calendar

        if let interval = calendar.dateInterval(of: .weekOfYear, for: date) {
            return interval
        }

        let start = calendar.startOfDay(for: date)
        return DateInterval(start: start, duration: 7 * 24 * 60 * 60)
    }

    public static func instances(
        inWeekContaining date: Date,
        catalog: CourseCatalog,
        calendar: Calendar = .autoupdatingCurrent,
        eventVisibilitySurface: EventVisibilitySurface = .timetable,
        includeCompletedEvents: Bool = false
    ) -> [ScheduledCourseInstance] {
        let week = weekInterval(containing: date, calendar: calendar)
        return instances(
            in: week,
            catalog: catalog,
            calendar: calendar,
            eventVisibilitySurface: eventVisibilitySurface,
            includeCompletedEvents: includeCompletedEvents
        )
    }

    public static func weekNumber(
        for date: Date,
        semester: Semester,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Int? {
        let semesterStart = calendar.startOfDay(for: semester.startsOn)
        let targetDate = calendar.startOfDay(for: date)
        guard targetDate >= semesterStart else { return nil }

        let elapsedDays = calendar.dateComponents([.day], from: semesterStart, to: targetDate).day ?? 0
        return elapsedDays / 7 + 1
    }

    public static func occursInWeek(_ weekNumber: Int, occurrence: CourseOccurrence) -> Bool {
        switch occurrence.weekPattern {
        case .everyWeek:
            true
        case .oddWeeks:
            weekNumber % 2 == 1
        case .evenWeeks:
            weekNumber % 2 == 0
        case .custom:
            occurrence.weekNumbers.contains(weekNumber)
        }
    }

    public static func instances(
        in interval: DateInterval,
        catalog: CourseCatalog,
        calendar: Calendar = .autoupdatingCurrent,
        eventVisibilitySurface: EventVisibilitySurface = .timetable,
        includeCompletedEvents: Bool = false
    ) -> [ScheduledCourseInstance] {
        guard let semester = catalog.activeSemester else { return [] }

        let visibleCourses = catalog.visibleCoursesForActiveSemester
        let visibleCourseIDs = Set(visibleCourses.map(\.id))
        let replacementClasses = catalog.replacementClassesForActiveSemester.filter { visibleCourseIDs.contains($0.courseID) }
        let cancellations = replacementClasses.filter { $0.kind == .cancellation }
        let extraClasses = replacementClasses.filter { $0.kind == .extra }

        let recurringInstances = visibleCourses.flatMap { course in
            course.occurrences.flatMap { occurrence in
                instances(
                    for: course,
                    occurrence: occurrence,
                    in: interval,
                    semester: semester,
                    calendar: calendar
                )
            }
        }

        let activeRecurringInstances = recurringInstances.filter { instance in
            !cancellations.contains { cancellation in
                cancels(cancellation, instance: instance, calendar: calendar)
            }
        }

        let extraInstances = extraClasses.compactMap { replacementClass in
            instance(
                for: replacementClass,
                courses: visibleCourses,
                in: interval,
                semester: semester,
                calendar: calendar
            )
        }

        let eventInstances = events(
            in: interval,
            catalog: catalog,
            semester: semester,
            surface: eventVisibilitySurface,
            includeCompletedEvents: includeCompletedEvents,
            calendar: calendar
        )

        return (activeRecurringInstances + extraInstances + eventInstances)
        .sorted { $0.startDate < $1.startDate }
    }

    public static func nextCourse(
        after date: Date = Date(),
        catalog: CourseCatalog,
        calendar: Calendar = .autoupdatingCurrent,
        eventVisibilitySurface: EventVisibilitySurface = .timetable,
        includeCompletedEvents: Bool = false,
        displayPolicy: NextItemDisplayPolicy? = nil
    ) -> ScheduledCourseInstance? {
        let fallbackSearchEnd = calendar.date(byAdding: .day, value: 21, to: date) ?? date.addingTimeInterval(21 * 24 * 60 * 60)
        let fullSearchEnd = catalog.activeSemester.map { max($0.endsOn, fallbackSearchEnd) } ?? fallbackSearchEnd
        let searchEnd = searchEnd(for: date, fullSearchEnd: fullSearchEnd, calendar: calendar, displayPolicy: displayPolicy)
        let interval = DateInterval(start: date, end: searchEnd)

        return instances(
            in: interval,
            catalog: catalog,
            calendar: calendar,
            eventVisibilitySurface: eventVisibilitySurface,
            includeCompletedEvents: includeCompletedEvents
        )
            .filter { displayDeadline(for: $0, policy: displayPolicy) > date }
            .min { left, right in
                if left.startDate == right.startDate {
                    return left.course.name < right.course.name
                }
                return left.startDate < right.startDate
            }
    }

    public static func remainingCoursesToday(
        after date: Date = Date(),
        catalog: CourseCatalog,
        calendar: Calendar = .autoupdatingCurrent,
        eventVisibilitySurface: EventVisibilitySurface = .timetable,
        includeCompletedEvents: Bool = false
    ) -> [ScheduledCourseInstance] {
        coursesToday(
            on: date,
            catalog: catalog,
            calendar: calendar,
            eventVisibilitySurface: eventVisibilitySurface,
            includeCompletedEvents: includeCompletedEvents
        )
            .filter { $0.endDate > date }
    }

    public static func coursesToday(
        on date: Date = Date(),
        catalog: CourseCatalog,
        calendar: Calendar = .autoupdatingCurrent,
        eventVisibilitySurface: EventVisibilitySurface = .timetable,
        includeCompletedEvents: Bool = false
    ) -> [ScheduledCourseInstance] {
        let startOfDay = calendar.startOfDay(for: date)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? date.addingTimeInterval(24 * 60 * 60)
        let interval = DateInterval(start: startOfDay, end: endOfDay)

        return instances(
            in: interval,
            catalog: catalog,
            calendar: calendar,
            eventVisibilitySurface: eventVisibilitySurface,
            includeCompletedEvents: includeCompletedEvents
        )
            .sorted { left, right in
                if left.startDate == right.startDate {
                    return left.course.name < right.course.name
                }
                return left.startDate < right.startDate
            }
    }

    public static func displayDeadline(
        for instance: ScheduledCourseInstance,
        policy: NextItemDisplayPolicy?
    ) -> Date {
        guard let policy else { return instance.endDate }

        if isPointEvent(instance) {
            return instance.startDate.addingTimeInterval(TimeInterval(policy.pointEventGraceMinutes * 60))
        }

        let duration = max(0, instance.endDate.timeIntervalSince(instance.startDate))
        let progress = Double(policy.durationProgressPercentage) / 100
        return instance.startDate.addingTimeInterval(duration * progress)
    }

    public static func searchEnd(
        for date: Date,
        fullSearchEnd: Date,
        calendar: Calendar = .autoupdatingCurrent,
        displayPolicy: NextItemDisplayPolicy?
    ) -> Date {
        guard displayPolicy?.onlyShowsToday == true,
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        else { return fullSearchEnd }

        return min(tomorrow, fullSearchEnd)
    }

    private static func isPointEvent(_ instance: ScheduledCourseInstance) -> Bool {
        guard case .event(let event, _) = instance.source else { return false }
        guard let endsAt = event.endsAt else { return true }
        return endsAt <= event.happensAt
    }

    private static func instances(
        for course: Course,
        occurrence: CourseOccurrence,
        in interval: DateInterval,
        semester: Semester,
        calendar: Calendar
    ) -> [ScheduledCourseInstance] {
        let calendar = calendar

        let startOfSearch = max(interval.start, semester.startsOn)
        let courseStartsOn = course.startsOn ?? semester.startsOn
        let courseEndsOn = course.endsOn ?? semester.endsOn
        let endOfSearch = min(interval.end, semester.endsOn, courseEndsOn)
        let effectiveStartOfSearch = max(startOfSearch, courseStartsOn)
        guard effectiveStartOfSearch < endOfSearch else { return [] }

        var cursor = calendar.startOfDay(for: effectiveStartOfSearch)
        var instances: [ScheduledCourseInstance] = []

        while cursor < endOfSearch {
            let weekday = calendar.component(.weekday, from: cursor)
            let weekNumber = weekNumber(for: cursor, semester: semester, calendar: calendar)
            if weekday == occurrence.weekday.rawValue,
               weekNumber.map({ occursInWeek($0, occurrence: occurrence) }) == true {
                var components = calendar.dateComponents([.year, .month, .day], from: cursor)
                components.hour = occurrence.startHour
                components.minute = occurrence.startMinute
                guard let startDate = calendar.date(from: components) else { break }
                let endDate = startDate.addingTimeInterval(TimeInterval(occurrence.durationMinutes * 60))

                if endDate > interval.start,
                   startDate < interval.end,
                   endDate > semester.startsOn,
                   startDate < semester.endsOn,
                   endDate > courseStartsOn,
                   startDate < courseEndsOn {
                    var courseForInstance = course
                    let occurrenceLocation = occurrence.location.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !occurrenceLocation.isEmpty {
                        courseForInstance.location = occurrenceLocation
                    }

                    instances.append(
                        ScheduledCourseInstance(
                            course: courseForInstance,
                            occurrence: occurrence,
                            startDate: startDate,
                            endDate: endDate
                        )
                    )
                }
            }

            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = nextDay
        }

        return instances
    }

    private static func instance(
        for replacementClass: ReplacementClass,
        courses: [Course],
        in interval: DateInterval,
        semester: Semester,
        calendar: Calendar
    ) -> ScheduledCourseInstance? {
        guard let course = courses.first(where: { $0.id == replacementClass.courseID }) else { return nil }

        let startDate = replacementClass.startsAt
        let endDate = startDate.addingTimeInterval(TimeInterval(replacementClass.durationMinutes * 60))
        let courseStartsOn = course.startsOn ?? semester.startsOn
        let courseEndsOn = course.endsOn ?? semester.endsOn
        guard endDate > interval.start,
              startDate < interval.end,
              endDate > semester.startsOn,
              startDate < semester.endsOn,
              endDate > courseStartsOn,
              startDate < courseEndsOn
        else { return nil }

        let components = calendar.dateComponents([.hour, .minute, .weekday], from: startDate)
        let occurrence = CourseOccurrence(
            id: replacementClass.id,
            weekday: Weekday(rawValue: components.weekday ?? Weekday.monday.rawValue) ?? .monday,
            startHour: components.hour ?? 8,
            startMinute: components.minute ?? 0,
            durationMinutes: replacementClass.durationMinutes
        )

        var courseForInstance = course
        let replacementLocation = replacementClass.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !replacementLocation.isEmpty {
            courseForInstance.location = replacementLocation
        }

        return ScheduledCourseInstance(
            course: courseForInstance,
            occurrence: occurrence,
            startDate: startDate,
            endDate: endDate,
            source: .replacement(replacementClass)
        )
    }

    private static func cancels(
        _ replacementClass: ReplacementClass,
        instance: ScheduledCourseInstance,
        calendar: Calendar
    ) -> Bool {
        guard replacementClass.kind == .cancellation,
              replacementClass.courseID == instance.course.id,
              replacementClass.occurrenceID == instance.occurrence.id
        else { return false }

        return calendar.isDate(replacementClass.startsAt, equalTo: instance.startDate, toGranularity: .minute)
    }

    private static func events(
        in interval: DateInterval,
        catalog: CourseCatalog,
        semester: Semester,
        surface: EventVisibilitySurface,
        includeCompletedEvents: Bool,
        calendar: Calendar
    ) -> [ScheduledCourseInstance] {
        let categories = Dictionary(uniqueKeysWithValues: catalog.eventCategories.map { ($0.id, $0) })

        return catalog.events.compactMap { event in
            guard let category = categories[event.categoryID],
                  category.isVisible(on: surface),
                  includeCompletedEvents || !event.isCompleted,
                  event.semesterID == nil || event.semesterID == semester.id
            else { return nil }

            return instance(
                for: event,
                category: category,
                courses: catalog.courses,
                in: interval,
                calendar: calendar
            )
        }
    }

    private static func instance(
        for event: CourseEvent,
        category: EventCategory,
        courses: [Course],
        in interval: DateInterval,
        calendar: Calendar
    ) -> ScheduledCourseInstance? {
        let displayEndDate = event.endsAt.map { max($0, event.happensAt.addingTimeInterval(5 * 60)) }
            ?? event.happensAt.addingTimeInterval(30 * 60)

        guard displayEndDate > interval.start,
              event.happensAt < interval.end
        else { return nil }

        let linkedCourse = event.courseID.flatMap { courseID in
            courses.first { $0.id == courseID }
        }

        let components = calendar.dateComponents([.hour, .minute, .weekday], from: event.happensAt)
        let durationMinutes = max(5, Int(displayEndDate.timeIntervalSince(event.happensAt) / 60))
        let occurrence = CourseOccurrence(
            id: event.id,
            weekday: Weekday(rawValue: components.weekday ?? Weekday.monday.rawValue) ?? .monday,
            startHour: components.hour ?? 8,
            startMinute: components.minute ?? 0,
            durationMinutes: durationMinutes
        )

        let location = event.location.trimmingCharacters(in: .whitespacesAndNewlines)
        let course = Course(
            id: linkedCourse?.id ?? event.id,
            semesterID: event.semesterID ?? linkedCourse?.semesterID ?? UUID(),
            name: event.title,
            location: location.isEmpty ? linkedCourse?.location ?? "" : location,
            instructor: "",
            colorHex: linkedCourse?.colorHex ?? category.colorHex,
            occurrences: [occurrence]
        )

        return ScheduledCourseInstance(
            course: course,
            occurrence: occurrence,
            startDate: event.happensAt,
            endDate: displayEndDate,
            source: .event(event, category)
        )
    }
}

private extension EventCategory {
    func isVisible(on surface: CourseSchedule.EventVisibilitySurface) -> Bool {
        switch surface {
        case .timetable:
            isVisibleInTimetable
        case .widget:
            isVisibleInWidget
        case .watch:
            isVisibleOnWatch
        }
    }
}
