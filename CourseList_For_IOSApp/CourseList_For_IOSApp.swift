import SwiftUI

@main
struct CourseList_For_IOSApp: App {
    @StateObject private var store: CourseStore
    @StateObject private var appSettings = AppSettings()
    @StateObject private var catalogSyncController: CourseCatalogSyncController
    @StateObject private var notificationScheduler = NotificationScheduler()
    @StateObject private var systemCalendarSyncController = SystemCalendarSyncController()

    init() {
        let catalogSyncController = CourseCatalogSyncController()
        _catalogSyncController = StateObject(wrappedValue: catalogSyncController)
        _store = StateObject(wrappedValue: CourseStore(syncController: catalogSyncController))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(appSettings)
                .environmentObject(catalogSyncController)
                .environmentObject(notificationScheduler)
                .environmentObject(systemCalendarSyncController)
                .preferredColorScheme(appSettings.appearanceMode.colorScheme)
                .onAppear {
                    catalogSyncController.start(with: store.catalog)
                }
                .task {
                    await notificationScheduler.refreshStatus()
                    await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
                    systemCalendarSyncController.refreshStatus()
                    if appSettings.syncCourseEventsToSystemCalendar {
                        await systemCalendarSyncController.sync(catalog: store.catalog)
                    }
                }
                .task(id: appSettings.notificationRefreshInterval.rawValue) {
                    await refreshNotificationSchedulePeriodically()
                }
                .onChange(of: store.catalog) { _, catalog in
                    Task {
                        await notificationScheduler.reschedule(catalog: catalog, settings: appSettings)
                        if appSettings.syncCourseEventsToSystemCalendar {
                            await systemCalendarSyncController.sync(catalog: catalog)
                        }
                    }
                }
                .onChange(of: appSettings.notificationScheduleToken) { _, _ in
                    Task {
                        await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
                    }
                }
                .onChange(of: appSettings.syncCourseEventsToSystemCalendar) { _, isEnabled in
                    Task {
                        if isEnabled {
                            let granted = await systemCalendarSyncController.requestAccessAndSync(catalog: store.catalog)
                            if !granted {
                                appSettings.syncCourseEventsToSystemCalendar = false
                            }
                        } else {
                            systemCalendarSyncController.disableSyncAndRemoveEvents()
                        }
                    }
                }
        }
    }

    private func refreshNotificationSchedulePeriodically() async {
        while !Task.isCancelled {
            let seconds = appSettings.notificationRefreshInterval.rawValue * 60
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return
            }

            guard appSettings.notificationsEnabled else { continue }
            await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
        }
    }
}
