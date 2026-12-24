import SwiftUI

@main
struct CourseMateApp: App {
    @StateObject private var store: CourseStore
    @StateObject private var catalogSyncController: CourseCatalogSyncController
    @StateObject private var notificationScheduler = NotificationScheduler()
    @StateObject private var systemCalendarSyncController = SystemCalendarSyncController()

    init() {
        let catalogSyncController = CourseCatalogSyncController()
        // Register the Watch delegate early, but wait for UIKit before reading protected data.
        catalogSyncController.start()
        _catalogSyncController = StateObject(wrappedValue: catalogSyncController)
        _store = StateObject(wrappedValue: CourseStore(syncController: catalogSyncController))
    }

    var body: some Scene {
        WindowGroup {
            CourseSession()
                .id(store.session)
                .environmentObject(store)
                .environmentObject(catalogSyncController)
                .environmentObject(notificationScheduler)
                .environmentObject(systemCalendarSyncController)
        }
        .backgroundTask(.appRefresh(NotificationScheduler.refreshIdentifier)) { [notificationScheduler, store] in
            await notificationScheduler.refreshInBackground(store: store)
        }
    }
}

private struct CourseSession: View {
    @EnvironmentObject private var store: CourseStore
    @StateObject private var appSettings = AppSettings()
    @EnvironmentObject private var notificationScheduler: NotificationScheduler
    @EnvironmentObject private var systemCalendarSyncController: SystemCalendarSyncController
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.state == .ready {
                activeSession
            } else {
                NavigationStack { DataBackupView() }
                    .onChange(of: scenePhase, initial: true) { _, phase in
                        if phase == .active, store.state == .inaccessible, UIApplication.shared.isProtectedDataAvailable {
                            store.reload()
                        }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                        if store.state == .inaccessible { store.reload() }
                    }
            }
        }
        .environmentObject(appSettings)
        .environment(\.locale, appSettings.language.locale)
        .preferredColorScheme(appSettings.appearanceMode.colorScheme)
    }

    private var activeSession: some View {
        RootView()
            .alert(appSettings.text.localized("保存失败", "Save failed"), isPresented: $store.saveFailed) {
                Button(appSettings.text.doneButton) {}
            } message: {
                Text(appSettings.text.localized("原课表已保留。请检查存储空间和课表权限后重试。", "Your previous schedule is intact. Check storage and access, then retry."))
            }
            .task(id: appSettings.notificationRefreshInterval.rawValue) {
                await refreshNotificationSchedulePeriodically()
            }
            .task(id: store.catalog) {
                guard scenePhase != .background else { return }
                await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
            }
            .onChange(of: appSettings.notificationScheduleToken) { _, _ in
                Task { await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings) }
            }
            .task(id: store.catalog) { await refreshCalendar() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { WidgetRefresh.finishOnBackground() }
                guard phase == .active else { return }
                Task {
                    guard store.state == .ready else { return }
                    await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
                    await refreshCalendar()
                }
            }
            .onChange(of: appSettings.syncCourseEventsToSystemCalendar) { _, isEnabled in
                guard isEnabled else { return }
                Task {
                    let granted = await systemCalendarSyncController.requestAccess()
                    guard appSettings.syncCourseEventsToSystemCalendar else { return }
                    if granted {
                        await refreshCalendar()
                    } else {
                        appSettings.syncCourseEventsToSystemCalendar = false
                    }
                }
            }
    }

    private func refreshCalendar() async {
        guard store.state == .ready else { return }
        if appSettings.syncCourseEventsToSystemCalendar {
            await systemCalendarSyncController.sync(catalog: store.catalog)
        } else {
            systemCalendarSyncController.finishPendingCleanup()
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

            guard scenePhase == .active, appSettings.notificationsEnabled else { continue }
            await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
        }
    }
}
