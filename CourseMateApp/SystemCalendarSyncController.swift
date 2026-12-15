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
    private let eventMapKey = "systemCalendarSync.sourceIDs"
    private let cleanupKey = "systemCalendarSync.pendingCleanup"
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

    func requestAccess() async -> Bool {
        do {
            let granted = try await requestFullAccess()
            refreshStatus()
            guard granted, canWriteCalendarEvents else { return false }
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
            let calendar = try courseMateCalendar()
            let desired = calendarCourseEvents(from: catalog, in: calendar) + calendarAppEvents(from: catalog, in: calendar)
            try reconcile(desired, in: calendar)
            defaults.removeObject(forKey: cleanupKey)
            lastSyncDate = Date()
            lastErrorMessage = nil
        } catch {
            eventStore.reset()
            lastErrorMessage = error.localizedDescription
        }
    }

    func finishPendingCleanup() {
        guard defaults.bool(forKey: cleanupKey) else { return }
        disableSyncAndRemoveEvents()
    }

    func disableSyncAndRemoveEvents() {
        defaults.set(true, forKey: cleanupKey)
        refreshStatus()
        guard canWriteCalendarEvents else { return }
        do {
            if let id = defaults.string(forKey: calendarIdentifierKey),
               let calendar = eventStore.calendar(withIdentifier: id) {
                try reconcile([], in: calendar)
            } else if !(defaults.stringArray(forKey: syncedEventIdentifiersKey) ?? []).isEmpty {
                return
            }
            defaults.removeObject(forKey: cleanupKey)
            lastSyncDate = Date()
            lastErrorMessage = nil
        } catch {
            eventStore.reset()
            lastErrorMessage = error.localizedDescription
        }
    }

    private func requestFullAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToEvents()
    }

    private func courseMateCalendar() throws -> EKCalendar {
        if let identifier = defaults.string(forKey: calendarIdentifierKey),
           let calendar = eventStore.calendar(withIdentifier: identifier) {
            return calendar
        }

        let calendar = EKCalendar(for: .event, eventStore: eventStore)
        calendar.title = "CourseMate"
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

    private typealias Entry = (key: String, event: EKEvent)

    // Limit edits to IDs created by this app inside its own calendar. Stage removals and
    // additions together so a failed save cannot delete the old schedule up front.
    private func reconcile(_ desired: [Entry], in calendar: EKCalendar) throws {
        let mapping = defaults.dictionary(forKey: eventMapKey) as? [String: String] ?? [:]
        let knownIDs = Set(defaults.stringArray(forKey: syncedEventIdentifiersKey) ?? []).union(mapping.values)
        var previous: [String: EKEvent] = [:]
        for id in knownIDs {
            if let event = eventStore.event(withIdentifier: id), event.calendar.calendarIdentifier == calendar.calendarIdentifier {
                previous[id] = event
            }
        }
        let legacyIDs = knownIDs.subtracting(mapping.values)
        var saved: [String: EKEvent] = [:]
        for (key, proposal) in desired where saved[key] == nil {
            var existing = mapping[key].flatMap { previous.removeValue(forKey: $0) }
            if existing == nil, let legacyID = legacyIDs.first(where: {
                guard let event = previous[$0] else { return false }
                return event.startDate == proposal.startDate && event.title == proposal.title
            }) {
                existing = previous.removeValue(forKey: legacyID)
            }
            let event = existing ?? proposal
            if existing == nil || event.title != proposal.title || event.startDate != proposal.startDate
                || event.endDate != proposal.endDate || (event.location ?? "") != (proposal.location ?? "")
                || (event.notes ?? "") != (proposal.notes ?? "") {
                if existing != nil {
                    event.title = proposal.title
                    event.startDate = proposal.startDate
                    event.endDate = proposal.endDate
                    event.location = proposal.location
                    event.notes = proposal.notes
                }
                try eventStore.save(event, span: .thisEvent, commit: false)
            }
            saved[key] = event
        }
        for obsolete in previous.values {
            try eventStore.remove(obsolete, span: .thisEvent, commit: false)
        }
        try eventStore.commit()
        let updated = saved.compactMapValues { $0.eventIdentifier }
        defaults.set(updated, forKey: eventMapKey)
        defaults.set(Array(updated.values), forKey: syncedEventIdentifiersKey)
        syncedItemCount = updated.count
    }

    private func calendarCourseEvents(from catalog: CourseCatalog, in calendar: EKCalendar) -> [Entry] {
        let now = Date()
        let systemCalendar = Calendar.autoupdatingCurrent
        let end = systemCalendar.date(byAdding: .day, value: syncHorizonDays, to: now) ?? now.addingTimeInterval(TimeInterval(syncHorizonDays * 24 * 60 * 60))
        let interval = DateInterval(start: now, end: end)

        return CourseSchedule.classInstances(
            in: interval, catalog: catalog, calendar: systemCalendar, onlyCurrentSemester: false
        )
            .map { instance in
                let event = EKEvent(eventStore: eventStore)
                event.calendar = calendar
                event.title = instance.course.name
                event.startDate = instance.startDate
                event.endDate = instance.endDate
                event.location = instance.course.location
                event.notes = courseNotes(for: instance)
                let key: String
                if case .replacement(let extra) = instance.source {
                    key = "extra." + extra.id.uuidString
                } else {
                    let day = systemCalendar.startOfDay(for: instance.startDate).timeIntervalSince1970
                    key = "class.\(instance.course.id).\(instance.occurrence.id).\(day)"
                }
                return (key, event)
            }
    }

    private func calendarAppEvents(from catalog: CourseCatalog, in calendar: EKCalendar) -> [Entry] {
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
                event.endDate = appEvent.effectiveEndDate > appEvent.happensAt ? appEvent.effectiveEndDate : appEvent.happensAt.addingTimeInterval(30 * 60)
                event.location = appEvent.location
                event.notes = appEvent.notes
                return ("event." + appEvent.id.uuidString, event)
            }
    }

    private func courseNotes(for instance: ScheduledCourseInstance) -> String {
        if instance.course.instructor.isEmpty {
            return "Synced from CourseMate"
        }
        return "Instructor: \(instance.course.instructor)\nSynced from CourseMate"
    }
}
