import BackgroundTasks
import Foundation
import SharedCourseKit
import UIKit
@preconcurrency import UserNotifications

@MainActor
final class NotificationScheduler: ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var pendingReminderCount = 0
    @Published private(set) var lastPendingReminderDate: Date?
    @Published private(set) var lastScheduleDate: Date?
    @Published private(set) var lastErrorMessage: String?

    private var pending: (CourseCatalog, NotificationSchedulingSettings)?
    private var scheduling = false
    private let center = UNUserNotificationCenter.current()
    private let reminderIdentifierPrefix = "coursemate-reminder."
    private let scheduleHorizonDays = 60
    static let maximumPendingReminders = 60
    static let refreshIdentifier = (Bundle.main.bundleIdentifier ?? "CourseMate") + ".reminders"

    var canScheduleNotifications: Bool {
        authorizationStatus == .authorized
            || authorizationStatus == .provisional
            || authorizationStatus == .ephemeral
    }

    func refreshStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
        _ = await scheduledReminders()
    }

    func refreshInBackground(store: CourseStore) async {
        guard store.state == .ready, UIApplication.shared.isProtectedDataAvailable else {
            // Leave the last good reminders untouched until the user's data is available.
            requestBackgroundRefresh()
            return
        }
        await reschedule(catalog: store.catalog, settings: AppSettings())
    }

    private func requestBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        request.earliestBeginDate = Date().addingTimeInterval(8 * 60 * 60)
        // iOS may disable or delay refresh. Foreground replenishment works independently.
        try? BGTaskScheduler.shared.submit(request)
    }

    func requestAuthorization(store: CourseStore, settings appSettings: AppSettings) async {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            await refreshStatus()
            await reschedule(catalog: store.catalog, settings: appSettings)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func reschedule(catalog: CourseCatalog, settings appSettings: AppSettings) async {
        pending = (catalog, NotificationSchedulingSettings(appSettings: appSettings))
        guard !scheduling else { return }
        scheduling = true
        defer { scheduling = false }
        while let (latest, settings) = pending {
            pending = nil
            await apply(latest, settings: settings)
        }
    }

    private func apply(_ catalog: CourseCatalog, settings: NotificationSchedulingSettings) async {
        authorizationStatus = await center.notificationSettings().authorizationStatus
        let existing = await scheduledReminders()
        guard pending == nil else { return }
        lastErrorMessage = nil
        guard settings.notificationsEnabled, settings.reminderScope != .none, canScheduleNotifications else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
            center.removePendingNotificationRequests(withIdentifiers: existing.map(\.identifier))
            pendingReminderCount = 0
            lastPendingReminderDate = nil
            return
        }

        if (settings.includesCourses && !catalog.courses.isEmpty) || (settings.includesEvents && !catalog.events.isEmpty) {
            requestBackgroundRefresh()
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
        }
        let requests = reminderRequests(catalog: catalog, settings: settings).prefix(Self.maximumPendingReminders)
        let prior = Dictionary(uniqueKeysWithValues: existing.map { ($0.identifier, $0) })
        let obsolete = Set(prior.keys).subtracting(requests.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: Array(obsolete))
        // Reuse matching identifiers. An interrupted refresh must not clear the whole queue.
        for request in requests {
            guard pending == nil else { return }
            if let old = prior[request.identifier], old.trigger == request.trigger,
               old.content == request.content { continue }
            do {
                try await center.add(request)
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }

        lastScheduleDate = Date()
        _ = await scheduledReminders()
    }

    private func scheduledReminders() async -> [UNNotificationRequest] {
        let requests = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(reminderIdentifierPrefix) }
        pendingReminderCount = requests.count
        lastPendingReminderDate = requests.compactMap(\.nextTriggerDate).max()
        return requests
    }

    private func reminderRequests(
        catalog: CourseCatalog,
        settings: NotificationSchedulingSettings
    ) -> [UNNotificationRequest] {
        let courseReminders = courseReminderRequests(catalog: catalog, settings: settings)
        let eventReminders = eventReminderRequests(catalog: catalog, settings: settings)
        // Resolve each system trigger once. Equal-time entries get a stable order at the limit.
        return (courseReminders + eventReminders)
            .compactMap { request in request.nextTriggerDate.map { (date: $0, request: request) } }
            .sorted { ($0.date, $0.request.identifier) < ($1.date, $1.request.identifier) }
            .map(\.request)
    }

    private func courseReminderRequests(
        catalog: CourseCatalog,
        settings: NotificationSchedulingSettings
    ) -> [UNNotificationRequest] {
        guard settings.includesCourses else { return [] }

        let now = Date()
        let calendar = Calendar.autoupdatingCurrent
        let end = calendar.date(byAdding: .day, value: scheduleHorizonDays, to: now) ?? now.addingTimeInterval(TimeInterval(scheduleHorizonDays * 24 * 60 * 60))
        let interval = DateInterval(start: now, end: end)

        return CourseSchedule.classInstances(
            in: interval, catalog: catalog, calendar: calendar, onlyCurrentSemester: settings.onlyCurrentSemester
        )
            .compactMap { instance in
                let fireDate = instance.startDate.addingTimeInterval(TimeInterval(-settings.courseReminderMinutes * 60))
                guard fireDate > now, !settings.isInQuietHours(fireDate, calendar: calendar) else { return nil }

                let content = UNMutableNotificationContent()
                content.title = settings.language.localized("即将上课", "Class Starting Soon")
                content.body = courseReminderBody(for: instance, language: settings.language)
                content.sound = .default
                content.categoryIdentifier = "course"

                return notificationRequest(
                    id: "course.\(instance.id)",
                    fireDate: fireDate,
                    content: content,
                    calendar: calendar
                )
            }
    }

    private func eventReminderRequests(
        catalog: CourseCatalog,
        settings: NotificationSchedulingSettings
    ) -> [UNNotificationRequest] {
        guard settings.includesEvents else { return [] }

        let now = Date()
        let calendar = Calendar.autoupdatingCurrent
        let activeSemesterID = catalog.activeSemester?.id

        return catalog.events
            .filter { !$0.isCompleted }
            .filter { event in
                guard settings.onlyCurrentSemester else { return true }
                return event.semesterID == nil || event.semesterID == activeSemesterID
            }
            .compactMap { event in
                let dueDate = event.effectiveEndDate
                let fireDate = dueDate.addingTimeInterval(TimeInterval(-settings.eventReminderMinutes * 60))
                guard fireDate > now, !settings.isInQuietHours(fireDate, calendar: calendar) else { return nil }

                let linkedCourse = event.courseID.flatMap { courseID in
                    catalog.courses.first { $0.id == courseID }
                }

                let content = UNMutableNotificationContent()
                content.title = settings.language.localized("事件提醒", "Event Reminder")
                content.body = eventReminderBody(for: event, linkedCourse: linkedCourse, language: settings.language)
                content.sound = .default
                content.categoryIdentifier = "event"

                return notificationRequest(
                    id: "event.\(event.id.uuidString)",
                    fireDate: fireDate,
                    content: content,
                    calendar: calendar
                )
            }
    }

    private func notificationRequest(
        id: String,
        fireDate: Date,
        content: UNNotificationContent,
        calendar: Calendar
    ) -> UNNotificationRequest? {
        // Preserve the absolute trigger time when the device moves between time zones.
        let components = calendar.dateComponents([.timeZone, .year, .month, .day, .hour, .minute], from: fireDate)
        guard calendar.date(from: components).map({ $0 > Date() }) == true else { return nil }
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: "\(reminderIdentifierPrefix)\(id)", content: content, trigger: trigger)
    }

    private func courseReminderBody(for instance: ScheduledCourseInstance, language: AppLanguage) -> String {
        let startTime = instance.startDate.formatted(.dateTime.hour().minute().locale(language.locale))
        let location = instance.course.location.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = language.localized("\(instance.course.name) \(startTime) 开始", "\(instance.course.name) starts at \(startTime)")
        return location.isEmpty ? start : "\(start) · \(location)"
    }

    private func eventReminderBody(for event: CourseEvent, linkedCourse: Course?, language: AppLanguage) -> String {
        let dueTime = event.effectiveEndDate.formatted(.dateTime.month().day().hour().minute().locale(language.locale))
        let due = language.localized("\(dueTime) 截止", "Due \(dueTime)")
        return [event.title, linkedCourse?.name, due].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct NotificationSchedulingSettings {
    let language: AppLanguage
    let notificationsEnabled: Bool
    let reminderScope: NotificationReminderScope
    let courseReminderMinutes: Int
    let eventReminderMinutes: Int
    let quietHoursEnabled: Bool
    let quietHoursStartMinutes: Int
    let quietHoursEndMinutes: Int
    let onlyCurrentSemester: Bool

    @MainActor
    init(appSettings: AppSettings) {
        language = appSettings.language
        notificationsEnabled = appSettings.notificationsEnabled
        reminderScope = appSettings.notificationReminderScope
        courseReminderMinutes = appSettings.courseReminderMinutes
        eventReminderMinutes = appSettings.eventReminderMinutes
        quietHoursEnabled = appSettings.quietHoursEnabled
        quietHoursStartMinutes = Self.minutesSinceStartOfDay(appSettings.quietHoursStart)
        quietHoursEndMinutes = Self.minutesSinceStartOfDay(appSettings.quietHoursEnd)
        onlyCurrentSemester = appSettings.remindersOnlyCurrentSemester
    }

    var includesCourses: Bool {
        reminderScope == .coursesAndEvents || reminderScope == .coursesOnly
    }

    var includesEvents: Bool {
        reminderScope == .coursesAndEvents || reminderScope == .eventsOnly
    }

    func isInQuietHours(_ date: Date, calendar: Calendar) -> Bool {
        guard quietHoursEnabled else { return false }

        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        if quietHoursStartMinutes <= quietHoursEndMinutes {
            return quietHoursStartMinutes <= minutes && minutes < quietHoursEndMinutes
        }

        return minutes >= quietHoursStartMinutes || minutes < quietHoursEndMinutes
    }

    private static func minutesSinceStartOfDay(_ date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}

private extension UNNotificationRequest {
    var nextTriggerDate: Date? {
        (trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
    }
}
