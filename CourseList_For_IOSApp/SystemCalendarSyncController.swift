import EventKit
import Foundation
import SharedCourseKit

@MainActor
final class SystemCalendarSyncController: ObservableObject {
    @Published private(set) var authorizationStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var syncedItemCount = 0
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var lastErrorMessage: String?

    private let eventStore = EKEventStore()
    private let defaults = UserDefaults.standard
    private let calendarIdentifierKey = "systemCalendarSync.calendarIdentifier"
    private let syncedEventIdentifiersKey = "systemCalendarSync.syncedEventIdentifiers"
    private let syncHorizonDays = 180

    var canWriteCalendarEvents: Bool {
        switch authorizationStatus {
        case .authorized, .fullAccess:
            true
        default:
            false
        }
    }

    func refreshStatus() {
        authorizationStatus = EKEventStore.authorizationStatus(for: .event)
    }

    func requestAccessAndSync(catalog: CourseCatalog) async -> Bool {
        do {
            let granted = try await requestFullAccess()
            refreshStatus()
            guard granted, canWriteCalendarEvents else { return false }
            await sync(catalog: catalog)
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            refreshStatus()
            return false
        }
    }

    func sync(catalog: CourseCatalog) async {
        refreshStatus()
        guard canWriteCalendarEvents else { return }

        do {
            try removeSyncedEvents()
            let calendar = try courseListCalendar()
            let newIdentifiers = try createCalendarEvents(from: catalog, in: calendar)
            defaults.set(newIdentifiers, forKey: syncedEventIdentifiersKey)
            syncedItemCount = newIdentifiers.count
            lastSyncDate = Date()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func disableSyncAndRemoveEvents() {
        refreshStatus()
        guard canWriteCalendarEvents else {
            defaults.removeObject(forKey: syncedEventIdentifiersKey)
            syncedItemCount = 0
            return
        }

        do {
            try removeSyncedEvents()
            syncedItemCount = 0
            lastSyncDate = Date()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func requestFullAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToEvents()
    }

    private func courseListCalendar() throws -> EKCalendar {
        if let identifier = defaults.string(forKey: calendarIdentifierKey),
           let calendar = eventStore.calendar(withIdentifier: identifier) {
            return calendar
        }

        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        calendar.title = "CourseList"
        calendar.cgColor = CGColor(red: 0.18, green: 0.50, blue: 0.93, alpha: 1)

        if let localSource = eventStore.sources.first(where: { $0.sourceType == .local }) {
            calendar.source = localSource
        } else if let defaultSource = eventStore.defaultCalendarForNewEvents?.source {
            calendar.source = defaultSource
        } else if let firstSource = eventStore.sources.first {
            calendar.source = firstSource
        }

        try eventStore.saveCalendar(calendar, commit: true)
        defaults.set(calendar.calendarIdentifier, forKey: calendarIdentifierKey)
        return calendar
    }

    private func createCalendarEvents(from catalog: CourseCatalog, in calendar: EKCalendar) throws -> [String] {
        let courseEvents = calendarCourseEvents(from: catalog, in: calendar)
        let appEvents = calendarAppEvents(from: catalog, in: calendar)
        let events = (courseEvents + appEvents).sorted { $0.startDate < $1.startDate }

        var identifiers: [String] = []
        for event in events {
            try eventStore.save(event, span: .thisEvent, commit: false)
            if let eventIdentifier = event.eventIdentifier {
                identifiers.append(eventIdentifier)
            }
        }
        try eventStore.commit()
        return identifiers
    }

    private func calendarCourseEvents(from catalog: CourseCatalog, in calendar: EKCalendar) -> [EKEvent] {
        let now = Date()
        let systemCalendar = Calendar.autoupdatingCurrent
        let end = systemCalendar.date(byAdding: .day, value: syncHorizonDays, to: now) ?? now.addingTimeInterval(TimeInterval(syncHorizonDays * 24 * 60 * 60))
        let interval = DateInterval(start: now, end: end)

        return catalogsForAllSemesters(catalog)
            .flatMap { catalogForSemester in
                CourseSchedule.instances(
                    in: interval,
                    catalog: catalogForSemester,
                    calendar: systemCalendar,
                    eventVisibilitySurface: .timetable
                )
            }
            .filter { instance in
                if case .event = instance.source {
                    return false
                }
                return true
            }
            .map { instance in
                let event = EKEvent(eventStore: eventStore)
                event.calendar = calendar
                event.title = instance.course.name
                event.startDate = instance.startDate
                event.endDate = instance.endDate
                event.location = instance.course.location
                event.notes = courseNotes(for: instance)
                return event
            }
    }

    private func calendarAppEvents(from catalog: CourseCatalog, in calendar: EKCalendar) -> [EKEvent] {
        let now = Date()
        let activeSemesterID = catalog.activeSemester?.id

        return catalog.events
            .filter { !$0.isCompleted }
            .filter { event in
                event.semesterID == nil || event.semesterID == activeSemesterID
            }
            .filter { $0.effectiveEndDate > now }
            .map { appEvent in
                let event = EKEvent(eventStore: eventStore)
                event.calendar = calendar
                event.title = appEvent.title
                event.startDate = appEvent.happensAt
                event.endDate = max(appEvent.effectiveEndDate, appEvent.happensAt.addingTimeInterval(30 * 60))
                event.location = appEvent.location
                event.notes = appEvent.notes
                return event
            }
    }

    private func removeSyncedEvents() throws {
        let identifiers = defaults.stringArray(forKey: syncedEventIdentifiersKey) ?? []
        for identifier in identifiers {
            guard let event = eventStore.event(withIdentifier: identifier) else { continue }
            try eventStore.remove(event, span: .thisEvent, commit: false)
        }
        if !identifiers.isEmpty {
            try eventStore.commit()
        }
        defaults.removeObject(forKey: syncedEventIdentifiersKey)
    }

    private func catalogsForAllSemesters(_ catalog: CourseCatalog) -> [CourseCatalog] {
        catalog.semesters.map { semester in
            var copy = catalog
            copy.semesters = catalog.semesters.map { current in
                var updated = current
                updated.isActive = current.id == semester.id
                return updated
            }
            return copy
        }
    }

    private func courseNotes(for instance: ScheduledCourseInstance) -> String {
        if instance.course.instructor.isEmpty {
            return "Synced from CourseList"
        }
        return "Instructor: \(instance.course.instructor)\nSynced from CourseList"
    }
}
