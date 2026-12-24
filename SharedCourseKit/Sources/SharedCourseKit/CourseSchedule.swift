import Foundation

public enum CourseSchedule {
    public enum EventVisibilitySurface: Sendable {
        case timetable
        case widget
        case watch
    }

    public static func weekInterval(containing date: Date, calendar: Calendar = .autoupdatingCurrent) -> DateInterval {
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

    private static func firstWeekStart(_ semester: Semester, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: semester.startsOn)
        guard let weekday = semester.firstWeekday else { return start }
        let offset = (calendar.component(.weekday, from: start) - weekday.rawValue + 7) % 7
        return calendar.date(byAdding: .day, value: -offset, to: start) ?? start
    }

    /// Preview the same boundaries used by the recurrence engine, clipped to actual term dates.
    public static func firstThreeWeeks(of semester: Semester, calendar: Calendar = .autoupdatingCurrent) -> [DateInterval] {
        let calendar = semester.schoolCalendar(using: calendar)
        let anchor = firstWeekStart(semester, calendar: calendar)
        let first = calendar.startOfDay(for: semester.startsOn)
        guard let end = calendar.dateInterval(of: .day, for: semester.endsOn)?.end else { return [] }
        return (0..<3).compactMap { index in
            guard let start = calendar.date(byAdding: .day, value: 7 * index, to: anchor),
                  let next = calendar.date(byAdding: .day, value: 7, to: start),
                  max(start, first) < min(next, end) else { return nil }
            return DateInterval(start: max(first, start), end: min(end, next))
        }
    }

    public static func weekNumber(
        for date: Date,
        semester: Semester,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Int? {
        let calendar = semester.schoolCalendar(using: calendar)
        let semesterStart = firstWeekStart(semester, calendar: calendar)
        let targetDate = calendar.startOfDay(for: date)
        guard targetDate >= calendar.startOfDay(for: semester.startsOn) else { return nil }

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
        let eventInstances = events(
            in: interval,
            catalog: catalog,
            semester: catalog.activeSemester,
            surface: eventVisibilitySurface,
            includeCompletedEvents: includeCompletedEvents,
            calendar: calendar
        )

        guard let semester = catalog.activeSemester else {
            return eventInstances.sorted(by: startsEarlier)
        }

        // View windows and single events are absolute instants. Only class rules run in school time.
        let school = semester.schoolCalendar(using: calendar)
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
                    calendar: school
                )
            }
        }

        let activeRecurringInstances = recurringInstances.filter { instance in
            !cancellations.contains { cancellation in
                cancels(cancellation, instance: instance, calendar: school)
            }
        }

        let extraInstances = extraClasses.compactMap { replacementClass in
            instance(
                for: replacementClass,
                courses: visibleCourses,
                in: interval,
                semester: semester,
                calendar: school
            )
        }

        return (activeRecurringInstances + extraInstances + eventInstances).sorted(by: startsEarlier)
    }

    private static func startsEarlier(_ left: ScheduledCourseInstance, _ right: ScheduledCourseInstance) -> Bool {
        if left.startDate == right.startDate { return left.course.name < right.course.name }
        return left.startDate < right.startDate
    }

    /// Reminders and system calendars both need classes, independent of event visibility.
    public static func classInstances(
        in interval: DateInterval, catalog: CourseCatalog, calendar: Calendar, onlyCurrentSemester: Bool
    ) -> [ScheduledCourseInstance] {
        let terms = onlyCurrentSemester ? [catalog.activeSemester].compactMap { $0 } : catalog.semesters
        return terms.flatMap { term in
            var active = term
            active.isActive = true
            let subset = CourseCatalog(semesters: [active], courses: catalog.courses,
                                       replacementClasses: catalog.replacementClasses)
            return instances(in: interval, catalog: subset, calendar: calendar)
        }
    }

    public static func nextCourse(
        after date: Date = Date(),
        catalog: CourseCatalog,
        calendar: Calendar = .autoupdatingCurrent,
        eventVisibilitySurface: EventVisibilitySurface = .timetable,
        includeCompletedEvents: Bool = false,
        displayPolicy: NextItemDisplayPolicy? = nil,
        includeCourses: Bool = true,
        includeEvents: Bool = true
    ) -> ScheduledCourseInstance? {
        let end = searchEnd(for: date, fullSearchEnd: fullSearchEnd(after: date, catalog: catalog, calendar: calendar),
                            calendar: calendar, displayPolicy: displayPolicy)
        return displayCandidates(from: date, to: end, catalog: catalog, calendar: calendar, surface: eventVisibilitySurface,
                                 includeCompletedEvents: includeCompletedEvents, policy: displayPolicy,
                                 includeCourses: includeCourses, includeEvents: includeEvents).first
    }

    private static func fullSearchEnd(after date: Date, catalog: CourseCatalog, calendar: Calendar) -> Date {
        let fallbackSearchEnd = calendar.date(byAdding: .day, value: 21, to: date) ?? date.addingTimeInterval(21 * 24 * 60 * 60)
        return catalog.activeSemester.map {
            max($0.schoolCalendar(using: calendar).dateInterval(of: .day, for: $0.endsOn)?.end ?? $0.endsOn, fallbackSearchEnd)
        } ?? fallbackSearchEnd
    }

    private static func displayCandidates(
        from date: Date, to end: Date, catalog: CourseCatalog, calendar: Calendar, surface: EventVisibilitySurface,
        includeCompletedEvents: Bool, policy: NextItemDisplayPolicy?, includeCourses: Bool, includeEvents: Bool
    ) -> [ScheduledCourseInstance] {
        let grace = TimeInterval(policy?.pointEventGraceMinutes ?? 0) * 60
        let interval = DateInterval(start: date.addingTimeInterval(-grace), end: end)
        return instances(
            in: interval,
            catalog: catalog,
            calendar: calendar,
            eventVisibilitySurface: surface,
            includeCompletedEvents: includeCompletedEvents
        )
            .filter { item in
                if case .event = item.source {
                    guard includeEvents else { return false }
                    if policy?.onlyShowsToday == true, isPointEvent(item),
                       item.startDate < calendar.startOfDay(for: date) { return false }
                } else if !includeCourses { return false }
                return displayDeadline(for: item, policy: policy) > date
            }
    }

    public struct DisplayChange: Sendable {
        public let date: Date
        public let item: ScheduledCourseInstance?
    }

    public enum DisplayPhase: Sendable { case upcoming, soon, started }

    public static func displayPhase(
        of item: ScheduledCourseInstance, at date: Date, countdownLead: TimeInterval
    ) -> DisplayPhase {
        if date >= item.startDate { return .started }
        return date >= item.startDate.addingTimeInterval(-countdownLead) ? .soon : .upcoming
    }

    /// Cover today and tomorrow in one pass, allowing for a delayed midnight refresh.
    /// Pass `countdownLead` to also get a change at the start of each item and that long before it.
    public static func widgetTimeline(
        from now: Date, catalog: CourseCatalog, calendar: Calendar = .autoupdatingCurrent,
        surface: EventVisibilitySurface, policy: NextItemDisplayPolicy,
        includeCourses: Bool = true, includeEvents: Bool = true, countdownLead: TimeInterval? = nil
    ) -> (changes: [DisplayChange], refresh: Date) {
        let midnight = calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
        let horizon = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        let end = policy.onlyShowsToday ? horizon : fullSearchEnd(after: now, catalog: catalog, calendar: calendar)
        let items = displayCandidates(from: now, to: end, catalog: catalog, calendar: calendar, surface: surface,
                                      includeCompletedEvents: false, policy: policy,
                                      includeCourses: includeCourses, includeEvents: includeEvents)
        var changes: [DisplayChange] = []
        var cursor = now
        var index = 0
        let maximumEntries = 48
        while cursor < horizon && changes.count < maximumEntries {
            let dayEnd = cursor < midnight ? midnight : horizon
            while index < items.count {
                let item = items[index]
                let expiredPoint = policy.onlyShowsToday && isPointEvent(item)
                    && item.startDate < calendar.startOfDay(for: cursor)
                if !expiredPoint && displayDeadline(for: item, policy: policy) > cursor { break }
                index += 1
            }
            var next: ScheduledCourseInstance?
            if index < items.count, !policy.onlyShowsToday || items[index].startDate < dayEnd {
                next = items[index]
            }
            changes.append(DisplayChange(date: cursor, item: next))
            var transition = policy.onlyShowsToday ? dayEnd : horizon
            if let next {
                transition = min(transition, displayDeadline(for: next, policy: policy))
                if surface == .watch || countdownLead != nil, next.startDate > cursor {
                    transition = min(transition, next.startDate)
                }
                if let countdownLead {
                    let countdownStart = next.startDate.addingTimeInterval(-countdownLead)
                    if countdownStart > cursor { transition = min(transition, countdownStart) }
                }
            }
            guard transition > cursor else { break }
            cursor = transition
        }
        let refresh = changes.count == maximumEntries ? changes.last?.date ?? cursor : cursor
        return (changes, min(refresh, midnight))
    }

    public struct CountdownChange: Equatable, Sendable {
        public let date: Date
        public let item: ScheduledCourseInstance?
        /// The span being counted down, or nil while the day's first countdown has not begun.
        public let span: DateInterval?
    }

    /// Back-to-back countdowns through the day: to the end of the current item, then across the break to the
    /// next one. Unlike `widgetTimeline`, an item stays until it ends. The day's first item has nothing before
    /// it to count from, so its countdown begins `firstLead` ahead of the start.
    public static func countdownTimeline(
        from now: Date, catalog: CourseCatalog, calendar: Calendar = .autoupdatingCurrent,
        surface: EventVisibilitySurface, includeCourses: Bool = true, includeEvents: Bool = true,
        firstLead: TimeInterval
    ) -> (changes: [CountdownChange], refresh: Date) {
        let midnight = calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
        let horizon = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        // Start at the beginning of the day: an item that already ended marks where the current break began.
        let items = instances(in: DateInterval(start: calendar.startOfDay(for: now), end: horizon),
                              catalog: catalog, calendar: calendar, eventVisibilitySurface: surface)
            .filter { item in
                if case .event = item.source { return includeEvents }
                return includeCourses
            }
        func end(_ item: ScheduledCourseInstance) -> Date { isPointEvent(item) ? item.startDate : item.endDate }

        func change(at date: Date) -> CountdownChange {
            // When items overlap, follow the one that began last, then return to the longer one.
            if let current = items.last(where: { $0.startDate <= date && date < end($0) }) {
                return CountdownChange(date: date, item: current,
                                       span: DateInterval(start: current.startDate, end: end(current)))
            }
            let dayStart = calendar.startOfDay(for: date)
            let dayEnd = date < midnight ? midnight : horizon
            guard let next = items.first(where: { $0.startDate > date && $0.startDate < dayEnd }) else {
                return CountdownChange(date: date, item: nil, span: nil)
            }
            let breakStart = items.map(end).filter { $0 >= dayStart && $0 <= date }.max()
            let start = breakStart ?? next.startDate.addingTimeInterval(-firstLead)
            return CountdownChange(date: date, item: next,
                                   span: start <= date ? DateInterval(start: start, end: next.startDate) : nil)
        }

        let moments = items.flatMap { [$0.startDate.addingTimeInterval(-firstLead), $0.startDate, end($0)] } + [midnight]
        var changes = [change(at: now)]
        for moment in Set(moments).filter({ $0 > now && $0 < horizon }).sorted() {
            let next = change(at: moment)
            if next.item != changes.last?.item || next.span != changes.last?.span { changes.append(next) }
        }
        let maximumEntries = 48
        guard changes.count > maximumEntries else { return (changes, midnight) }
        return (Array(changes.prefix(maximumEntries)), min(changes[maximumEntries].date, midnight))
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
    }

    public static func displayDeadline(
        for instance: ScheduledCourseInstance,
        policy: NextItemDisplayPolicy?
    ) -> Date {
        guard let policy else { return instance.endDate }

        if isPointEvent(instance) {
            return instance.startDate.addingTimeInterval(TimeInterval(policy.pointEventGraceMinutes) * 60)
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

    public static func isPointEvent(_ instance: ScheduledCourseInstance) -> Bool {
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
        // Semester and course boundaries come from date-only pickers. Include both days.
        let first = calendar.startOfDay(for: max(semester.startsOn, course.startsOn ?? semester.startsOn))
        let last = calendar.startOfDay(for: min(semester.endsOn, course.endsOn ?? semester.endsOn))
        let lookback = interval.start.addingTimeInterval(-TimeInterval(occurrence.durationMinutes) * 60)
        var cursor = max(first, calendar.startOfDay(for: lookback))
        guard cursor <= last, cursor < interval.end else { return [] }
        let delta = (occurrence.weekday.rawValue - calendar.component(.weekday, from: cursor) + 7) % 7
        guard let firstMatch = calendar.date(byAdding: .day, value: delta, to: cursor),
              var week = weekNumber(for: firstMatch, semester: semester, calendar: calendar) else { return [] }
        cursor = firstMatch
        var instances: [ScheduledCourseInstance] = []

        while cursor <= last && cursor < interval.end {
            let weekday = calendar.component(.weekday, from: cursor)
            if weekday == occurrence.weekday.rawValue,
               occursInWeek(week, occurrence: occurrence) {
                var components = calendar.dateComponents([.year, .month, .day], from: cursor)
                components.hour = occurrence.startHour
                components.minute = occurrence.startMinute
                guard let startDate = calendar.date(from: components) else { break }
                let endDate = startDate.addingTimeInterval(TimeInterval(occurrence.durationMinutes) * 60)

                if endDate > interval.start,
                   startDate < interval.end {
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

            guard let nextDay = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = nextDay
            week += 1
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
        let endDate = startDate.addingTimeInterval(TimeInterval(replacementClass.durationMinutes) * 60)
        let courseStartsOn = course.startsOn ?? semester.startsOn
        let courseEndsOn = course.endsOn ?? semester.endsOn
        guard endDate > interval.start,
              startDate < interval.end,
              calendar.startOfDay(for: startDate) >= calendar.startOfDay(for: max(semester.startsOn, courseStartsOn)),
              calendar.startOfDay(for: startDate) <= calendar.startOfDay(for: min(semester.endsOn, courseEndsOn))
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
              replacementClass.courseID == instance.course.id else { return false }
        if let id = replacementClass.occurrenceID {
            return id == instance.occurrence.id && calendar.isDate(replacementClass.startsAt, inSameDayAs: instance.startDate)
        }
        // Legacy records without an occurrence identifier can only match by exact time.
        return calendar.isDate(replacementClass.startsAt, equalTo: instance.startDate, toGranularity: .minute)
    }

    private static func events(
        in interval: DateInterval,
        catalog: CourseCatalog,
        semester: Semester?,
        surface: EventVisibilitySurface,
        includeCompletedEvents: Bool,
        calendar: Calendar
    ) -> [ScheduledCourseInstance] {
        let categories = Dictionary(uniqueKeysWithValues: catalog.eventCategories.map { ($0.id, $0) })

        return catalog.events.compactMap { event in
            guard let category = categories[event.categoryID],
                  category.isVisible(on: surface),
                  includeCompletedEvents || !event.isCompleted,
                  event.semesterID == nil || event.semesterID == semester?.id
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
        let displayEndDate = event.displayEndDate

        guard displayEndDate > interval.start,
              event.happensAt < interval.end
        else { return nil }

        let linkedCourse = event.courseID.flatMap { courseID in
            courses.first { $0.id == courseID }
        }

        let components = calendar.dateComponents([.hour, .minute, .weekday], from: event.happensAt)
        let durationMinutes = max(1, Int(displayEndDate.timeIntervalSince(event.happensAt) / 60))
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
            semesterID: event.semesterID ?? linkedCourse?.semesterID ?? event.id,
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
