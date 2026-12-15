import SwiftUI

@main
struct CourseMateApp: App {
    @StateObject private var store: CourseStore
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
            CourseSession()
                .id(store.session)
                .environmentObject(store)
                .environmentObject(catalogSyncController)
                .environmentObject(notificationScheduler)
                .environmentObject(systemCalendarSyncController)
        }
    }
}

private struct CourseSession: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var catalogSyncController: CourseCatalogSyncController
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
                    .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                        if store.state == .inaccessible { store.reload() }
                    }
            }
        }
        .environmentObject(appSettings)
        .preferredColorScheme(appSettings.appearanceMode.colorScheme)
    }

    private var activeSession: some View {
        RootView()
            .alert(appSettings.text.localized("保存失败", "Save failed"), isPresented: $store.saveFailed) {
                Button(appSettings.text.doneButton) {}
            } message: {
                Text(appSettings.text.localized("原课表已保留。请检查存储空间和课表权限后重试。", "Your previous schedule is intact. Check storage and access, then retry."))
            }
            .onAppear {
                catalogSyncController.start(with: store.catalog)
            }
            .task(id: appSettings.notificationRefreshInterval.rawValue) {
                await refreshNotificationSchedulePeriodically()
            }
            .task(id: store.catalog) {
                await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
            }
            .onChange(of: appSettings.notificationScheduleToken) { _, _ in
                Task { await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings) }
            }
            .task(id: store.catalog) { await refreshCalendar() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await refreshCalendar() } }
            }
            .onChange(of: appSettings.syncCourseEventsToSystemCalendar) { _, isEnabled in
                Task {
                    if isEnabled {
                        let granted = await systemCalendarSyncController.requestAccess()
                        guard appSettings.syncCourseEventsToSystemCalendar else { return }
                        if granted {
                            await refreshCalendar()
                        } else {
                            appSettings.syncCourseEventsToSystemCalendar = false
                        }
                    } else {
                        systemCalendarSyncController.disableSyncAndRemoveEvents()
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

            guard appSettings.notificationsEnabled else { continue }
            await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
        }
    }
}
