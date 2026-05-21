import Foundation
import SharedCourseKit
@preconcurrency import UserNotifications

@MainActor
final class NotificationScheduler: ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var pendingReminderCount = 0
    @Published private(set) var lastScheduleDate: Date?
    @Published private(set) var lastErrorMessage: String?

    private let center = UNUserNotificationCenter.current()
    private let reminderIdentifierPrefix = "course-list-reminder."
    private let scheduleHorizonDays = 60
    private let maximumPendingReminders = 60

    var canScheduleNotifications: Bool {
        authorizationStatus == .authorized
            || authorizationStatus == .provisional
            || authorizationStatus == .ephemeral
    }

    func refreshStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
        await refreshPendingCount()
    }

    func requestAuthorization(catalog: CourseCatalog, settings appSettings: AppSettings) async {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            await refreshStatus()
            await reschedule(catalog: catalog, settings: appSettings)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func reschedule(catalog: CourseCatalog, settings appSettings: AppSettings) async {
        await refreshStatus()
        await removeScheduledCourseListReminders()

        let settings = NotificationSchedulingSettings(appSettings: appSettings)
        guard settings.notificationsEnabled, settings.reminderScope != .none, canScheduleNotifications else {
            pendingReminderCount = 0
            return
        }

        let requests = reminderRequests(catalog: catalog, settings: settings)
        for request in requests.prefix(maximumPendingReminders) {
            do {
                try await center.add(request)
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }

        lastScheduleDate = Date()
        await refreshPendingCount()
    }

    private func refreshPendingCount() async {
        let requests = await center.pendingNotificationRequests()
        pendingReminderCount = requests.filter { $0.identifier.hasPrefix(reminderIdentifierPrefix) }.count
    }

    private func removeScheduledCourseListReminders() async {
        let requests = await center.pendingNotificationRequests()
        let identifiers = requests
            .map(\.identifier)
            .filter { $0.hasPrefix(reminderIdentifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func reminderRequests(
        catalog: CourseCatalog,
        settings: NotificationSchedulingSettings
    ) -> [UNNotificationRequest] {
        let courseReminders = courseReminderRequests(catalog: catalog, settings: settings)
        let eventReminders = eventReminderRequests(catalog: catalog, settings: settings)
        return (courseReminders + eventReminders)
            .sorted { left, right in
                (left.nextTriggerDate ?? .distantFuture) < (right.nextTriggerDate ?? .distantFuture)
            }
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

        return catalogsForScheduling(catalog, onlyCurrentSemester: settings.onlyCurrentSemester)
            .flatMap { catalogForSemester in
                CourseSchedule.instances(
                    in: interval,
                    catalog: catalogForSemester,
                    calendar: calendar,
                    eventVisibilitySurface: .timetable
                )
            }
            .filter { instance in
                if case .event = instance.source {
                    return false
                }
                return true
            }
            .compactMap { instance in
                let fireDate = instance.startDate.addingTimeInterval(TimeInterval(-settings.courseReminderMinutes * 60))
                guard fireDate > now, !settings.isInQuietHours(fireDate, calendar: calendar) else { return nil }

                let content = UNMutableNotificationContent()
                content.title = "即将上课"
                content.body = courseReminderBody(for: instance)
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
                content.title = "事件提醒"
                content.body = eventReminderBody(for: event, linkedCourse: linkedCourse)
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

    private func catalogsForScheduling(
        _ catalog: CourseCatalog,
        onlyCurrentSemester: Bool
    ) -> [CourseCatalog] {
        guard !onlyCurrentSemester else { return [catalog] }

        return catalog.semesters.map { semester in
            var copy = catalog
            copy.semesters = catalog.semesters.map { current in
                var updated = current
                updated.isActive = current.id == semester.id
                return updated
            }
            return copy
        }
    }

    private func notificationRequest(
        id: String,
        fireDate: Date,
        content: UNNotificationContent,
        calendar: Calendar
    ) -> UNNotificationRequest? {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        guard calendar.date(from: components).map({ $0 > Date() }) == true else { return nil }
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: "\(reminderIdentifierPrefix)\(id)", content: content, trigger: trigger)
    }

    private func courseReminderBody(for instance: ScheduledCourseInstance) -> String {
        let startTime = instance.startDate.formatted(date: .omitted, time: .shortened)
        let location = instance.course.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if location.isEmpty {
            return "\(instance.course.name) \(startTime) 开始"
        }
        return "\(instance.course.name) \(startTime) 开始，地点：\(location)"
    }

    private func eventReminderBody(for event: CourseEvent, linkedCourse: Course?) -> String {
        let dueTime = event.effectiveEndDate.formatted(date: .abbreviated, time: .shortened)
        if let linkedCourse {
            return "\(event.title) · \(linkedCourse.name) · 截止：\(dueTime)"
        }
        return "\(event.title) 截止：\(dueTime)"
    }
}

private struct NotificationSchedulingSettings {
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
