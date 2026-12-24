import SharedCourseKit
import SwiftUI
import UIKit
import UserNotifications
import EventKit

struct SettingsView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var syncController: CourseCatalogSyncController
    @EnvironmentObject private var notificationScheduler: NotificationScheduler
    @EnvironmentObject private var systemCalendarSyncController: SystemCalendarSyncController
    @State private var isConfirmingReset = false
    @State private var isConfirmingCalendarCleanup = false

    private var text: AppText {
        appSettings.text
    }

    private var courseReminderOptions: [Int] {
        Array(Set([5, 10, 15, 30, appSettings.customCourseReminderMinutes])).sorted()
    }

    private var widgetShowsNextCourseBinding: Binding<Bool> {
        Binding {
            appSettings.widgetShowsNextCourse
        } set: { newValue in
            if newValue || appSettings.widgetShowsNextEvent {
                appSettings.widgetShowsNextCourse = newValue
            }
        }
    }

    private var widgetShowsNextEventBinding: Binding<Bool> {
        Binding {
            appSettings.widgetShowsNextEvent
        } set: { newValue in
            if newValue || appSettings.widgetShowsNextCourse {
                appSettings.widgetShowsNextEvent = newValue
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                Section {
                    settingsLink(
                        title: text.localized("数据与备份", "Data & Backups"),
                        subtitle: text.localized("导入课程、备份和恢复课表", "Import courses, back up and restore schedules"),
                        systemImage: "externaldrive.fill",
                        tint: .indigo,
                        destination: DataBackupView()
                    )
                }
                primarySettingsSection
                connectedSettingsSection
                supportSettingsSection
            }
            .navigationTitle(text.settingsTitle)
            .alert(text.localized("重置设置？", "Reset Settings?"), isPresented: $isConfirmingReset) {
                Button(text.localized("重置", "Reset"), role: .destructive) {
                    appSettings.resetToDefaults()
                    store.syncToWatch()
                }
                Button(text.cancelButton, role: .cancel) {}
            } message: {
                Text(text.localized("课程、学期和事件数据会保留，只恢复设置默认值。", "Courses, semesters, and events stay untouched. Only settings return to defaults."))
            }
            .onChange(of: appSettings.language) { _, _ in
                reloadWidgets()
                store.syncToWatch()
            }
            .onChange(of: appSettings.widgetShowsNextCourse) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.widgetShowsNextEvent) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.widgetShowsLocation) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.widgetShowsInstructor) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.lockScreenDetail) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.lockScreenShowsEvents) { _, _ in reloadWidgets() }
            .onChange(of: [appSettings.alwaysOnTime, appSettings.alwaysOnName, appSettings.alwaysOnLocation]) { _, _ in
                reloadWidgets()
            }
            .onChange(of: appSettings.widgetDurationEventAdvancePercentage) { _, _ in
                reloadWidgets()
                store.syncToWatch()
            }
            .onChange(of: appSettings.widgetPointEventGraceMinutes) { _, _ in
                reloadWidgets()
                store.syncToWatch()
            }
            .onChange(of: appSettings.widgetOnlyShowsToday) { _, _ in
                reloadWidgets()
                store.syncToWatch()
            }
            .onChange(of: appSettings.globallyShowsEventsInWidget) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.globallyShowsEventsOnWatch) { _, _ in store.syncToWatch() }
            .task {
                await notificationScheduler.refreshStatus()
                systemCalendarSyncController.refreshStatus()
            }
        }
    }

    private var primarySettingsSection: some View {
        Section {
            settingsLink(
                title: text.localized("课表显示", "Schedule Display"),
                subtitle: scheduleDisplaySummary,
                systemImage: "calendar",
                tint: .blue,
                destination: settingsPage(title: text.localized("课表显示", "Schedule Display")) {
                    scheduleDisplaySection
                }
            )

            settingsLink(
                title: text.localized("提醒通知", "Notifications"),
                subtitle: notificationStatusText,
                systemImage: "bell.badge.fill",
                tint: .red,
                destination: settingsPage(title: text.localized("提醒通知", "Notifications")) {
                    notificationSection
                }
            )

            settingsLink(
                title: text.localized("显示与外观", "Display & Appearance"),
                subtitle: appearanceSummary,
                systemImage: "paintpalette.fill",
                tint: .purple,
                destination: settingsPage(title: text.localized("显示与外观", "Display & Appearance")) {
                    appearanceSection
                }
            )
        }
    }

    private var connectedSettingsSection: some View {
        Section {
            settingsLink(
                title: text.localized("锁屏小组件", "Lock Screen Widget"),
                subtitle: appSettings.lockScreenDetail.title(language: appSettings.language),
                systemImage: "lock.fill",
                tint: .indigo,
                destination: settingsPage(title: text.localized("锁屏小组件", "Lock Screen Widget")) {
                    lockScreenSection
                    lockScreenEventsSection
                    alwaysOnSection
                }
            )

            settingsLink(
                title: text.localized("Widget 与 Apple Watch", "Widget & Apple Watch"),
                subtitle: widgetWatchSummary,
                systemImage: "applewatch",
                tint: .green,
                destination: settingsPage(title: text.localized("Widget 与 Apple Watch", "Widget & Apple Watch")) {
                    widgetAndWatchSection
                }
            )

            settingsLink(
                title: text.localized("系统日历", "System Calendar"),
                subtitle: calendarAuthorizationStatusText,
                systemImage: "calendar.badge.clock",
                tint: .orange,
                destination: settingsPage(title: text.localized("系统日历", "System Calendar")) {
                    calendarSection
                }
            )

            settingsLink(
                title: text.localized("事件管理偏好", "Event Preferences"),
                subtitle: eventPreferenceSummary,
                systemImage: "checklist",
                tint: .teal,
                destination: settingsPage(title: text.localized("事件管理偏好", "Event Preferences")) {
                    eventPreferenceSection
                }
            )
        }
    }

    private var supportSettingsSection: some View {
        Section {
            settingsLink(
                title: text.localized("关于与维护", "About & Maintenance"),
                subtitle: appVersionText,
                systemImage: "info.circle.fill",
                tint: .gray,
                destination: settingsPage(title: text.localized("关于与维护", "About & Maintenance")) {
                    aboutSection
                    maintenanceSection
                }
            )
        }
    }

    private var languageSection: some View {
        Section {
            Picker(text.languagePickerTitle, selection: $appSettings.language) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.displayName).tag(language)
                }
            }
        } header: {
            Text(text.languageSection)
        } footer: {
            Text(text.languageFooter)
        }
    }

    private func settingsPage<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        Form {
            content()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func settingsLink<Destination: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        destination: Destination
    ) -> some View {
        NavigationLink {
            destination
        } label: {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(tint, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var scheduleDisplaySection: some View {
        Section(text.localized("课表显示", "Schedule Display")) {
            Picker(text.localized("每屏显示", "Visible Days"), selection: $appSettings.scheduleDayViewport) {
                ForEach(ScheduleDayViewport.allCases) { viewport in
                    Text(viewport.title(language: appSettings.language)).tag(viewport)
                }
            }
            Toggle(text.localized("显示周末", "Show Weekends"), isOn: $appSettings.showsWeekends)

            Stepper(value: $appSettings.scheduleStartHour, in: 0...23) {
                LabeledContent(text.localized("默认开始时间", "Default Start")) {
                    Text(hourText(appSettings.scheduleStartHour))
                }
            }

            Stepper(value: $appSettings.scheduleEndHour, in: 1...24) {
                LabeledContent(text.localized("默认结束时间", "Default End")) {
                    Text(hourText(appSettings.scheduleEndHour))
                }
            }

            Picker(text.localized("打开课表时滚动到", "Open Schedule At"), selection: $appSettings.initialScrollTarget) {
                ForEach(ScheduleInitialScrollTarget.allCases) { target in
                    Text(target.title(language: appSettings.language)).tag(target)
                }
            }

            Picker(text.localized("一周从", "Week Starts On"), selection: $appSettings.weekStart) {
                ForEach(ScheduleWeekStart.allCases) { start in
                    Text(start.title(language: appSettings.language)).tag(start)
                }
            }
        }
    }

    private var notificationSection: some View {
        Section {
            LabeledContent(text.localized("通知权限", "Notification Permission")) {
                Text(notificationStatusText)
            }

            LabeledContent(text.localized("已计划提醒", "Scheduled Reminders")) {
                Text("\(notificationScheduler.pendingReminderCount)")
            }
            if let lastReminder = notificationScheduler.lastPendingReminderDate {
                LabeledContent(text.localized("最晚一条提醒", "Last Scheduled Reminder"),
                               value: text.abbreviatedDateTime(lastReminder))
            }

            Toggle(text.localized("启用提醒", "Enable Reminders"), isOn: $appSettings.notificationsEnabled)

            if notificationScheduler.authorizationStatus == .notDetermined {
                Button {
                    Task {
                        await notificationScheduler.requestAuthorization(store: store, settings: appSettings)
                    }
                } label: {
                    Label(text.localized("允许通知", "Allow Notifications"), systemImage: "bell.badge")
                }
            } else if notificationScheduler.authorizationStatus == .denied {
                Button {
                    openSystemSettings()
                } label: {
                    Label(text.localized("打开系统通知设置", "Open System Notification Settings"), systemImage: "gearshape")
                }
            } else {
                Button {
                    Task {
                        await notificationScheduler.reschedule(catalog: store.catalog, settings: appSettings)
                    }
                } label: {
                    Label(text.localized("重新生成提醒", "Rebuild Reminders"), systemImage: "arrow.triangle.2.circlepath")
                }
            }

            if appSettings.notificationsEnabled {
                Picker(text.localized("提醒范围", "Reminder Scope"), selection: $appSettings.notificationReminderScope) {
                    ForEach(NotificationReminderScope.allCases) { scope in
                        Text(scope.title(language: appSettings.language)).tag(scope)
                    }
                }

                Picker(text.localized("前台刷新间隔", "Foreground Refresh Interval"), selection: $appSettings.notificationRefreshInterval) {
                    ForEach(NotificationRefreshInterval.allCases) { interval in
                        Text(interval.title(language: appSettings.language)).tag(interval)
                    }
                }

                if appSettings.notificationReminderScope == .coursesAndEvents || appSettings.notificationReminderScope == .coursesOnly {
                    Picker(text.localized("上课前提醒", "Course Reminder"), selection: $appSettings.courseReminderMinutes) {
                        ForEach(courseReminderOptions, id: \.self) { minutes in
                            Text(minuteText(minutes)).tag(minutes)
                        }
                    }

                    Stepper(value: $appSettings.customCourseReminderMinutes, in: 1...180) {
                        LabeledContent(text.localized("自定义上课提醒", "Custom Course Reminder")) {
                            Text(minuteText(appSettings.customCourseReminderMinutes))
                        }
                    }
                    .onChange(of: appSettings.customCourseReminderMinutes) { _, newValue in
                        appSettings.courseReminderMinutes = newValue
                    }
                }

                if appSettings.notificationReminderScope == .coursesAndEvents || appSettings.notificationReminderScope == .eventsOnly {
                    Stepper(value: $appSettings.eventReminderMinutes, in: 0...10080, step: 15) {
                        LabeledContent(text.localized("事件截止前提醒", "Event Due Reminder")) {
                            Text(minuteText(appSettings.eventReminderMinutes))
                        }
                    }
                }
            }

            if let lastScheduleDate = notificationScheduler.lastScheduleDate {
                LabeledContent(text.localized("上次生成", "Last Rebuilt")) {
                    Text(text.abbreviatedDateTime(lastScheduleDate))
                }
            }

            if let lastErrorMessage = notificationScheduler.lastErrorMessage {
                LabeledContent(text.localized("通知错误", "Notification Error")) {
                    Text(lastErrorMessage)
                        .multilineTextAlignment(.trailing)
                }
            }

            Toggle(text.localized("启用免打扰时段", "Enable Quiet Hours"), isOn: $appSettings.quietHoursEnabled)

            if appSettings.quietHoursEnabled {
                DatePicker(text.localized("开始", "Starts"), selection: $appSettings.quietHoursStart, displayedComponents: .hourAndMinute)
                DatePicker(text.localized("结束", "Ends"), selection: $appSettings.quietHoursEnd, displayedComponents: .hourAndMinute)
            }

            Toggle(text.localized("只提醒当前学期内容", "Current Semester Reminders Only"), isOn: $appSettings.remindersOnlyCurrentSemester)
        } header: {
            Text(text.localized("提醒通知", "Notifications"))
        } footer: {
            Text(text.localized("最多提前安排 \(NotificationScheduler.maximumPendingReminders) 条提醒，跳过免打扰时段。打开 App 时会补充提醒。后台刷新时间由系统决定，建议定期回来检查。", "Up to \(NotificationScheduler.maximumPendingReminders) reminders are scheduled outside quiet hours. Opening the app replenishes them. Background refresh depends on the system, so check back periodically."))
        }
    }

    private var lockScreenSection: some View {
        Section {
            Picker(text.localized("显示内容", "Shows"), selection: $appSettings.lockScreenDetail) {
                ForEach(LockScreenDetail.allCases) { detail in
                    Text(detail.title(language: appSettings.language)).tag(detail)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text(text.localized("显示内容", "Shows"))
        } footer: {
            Text(text.localized("选择“仅时间”后，课名会显示为“课程”或“事件”，地点也会隐藏，手机解锁后同样如此。桌面小组件不受影响。\n\n圆形样式会连续倒计时：上课时到下课，下课后到当天的下一项。", "Time Only replaces names with “Class” or “Event” and hides locations, even after the phone unlocks. Home Screen widgets are not affected.\n\nThe circular style counts down to the end of class, then to the next item that day."))
        }
    }

    private var lockScreenEventsSection: some View {
        Section {
            Toggle(text.localized("显示事件", "Show Events"), isOn: $appSettings.lockScreenShowsEvents)
                .disabled(!appSettings.globallyShowsEventsInWidget)
        } footer: {
            Text(lockScreenEventsNote)
        }
    }

    private var lockScreenEventsNote: String {
        if !appSettings.globallyShowsEventsInWidget {
            return text.localized("“事件显示在 Widget”已关闭，锁屏也不会显示事件。请先在“事件管理偏好”中打开。", "“Show Events in Widget” is off, so the Lock Screen cannot show events. Turn it on in Event Preferences first.")
        }
        if appSettings.lockScreenShowsEvents, !store.catalog.eventCategories.contains(where: \.isVisibleInWidget) {
            return text.localized("现在还没有事件分类可以显示在小组件中。请在“事件”页编辑分类，打开“在小组件显示”。", "No event category can appear in widgets yet. Edit a category in Events and turn on Show in Widget.")
        }
        return text.localized("关闭后，锁屏只显示课程，圆形样式也只倒计时课程。事件所属的分类需要打开“在小组件显示”。桌面小组件不受影响。", "When off, the Lock Screen shows classes only, and the circular style counts down classes only. An event appears only if its category has Show in Widget turned on. Home Screen widgets are not affected.")
    }

    private var alwaysOnSection: some View {
        Section {
            alwaysOnPicker(text.localized("时间", "Time"), selection: $appSettings.alwaysOnTime)
            alwaysOnPicker(text.localized("课名", "Name"), selection: $appSettings.alwaysOnName)
            alwaysOnPicker(text.localized("地点", "Location"), selection: $appSettings.alwaysOnLocation)
        } header: {
            Text(text.localized("息屏时", "While Dimmed"))
        } footer: {
            Text(text.localized("手机息屏但仍显示锁屏时使用，点亮屏幕后恢复。需要支持“全天候显示”的 iPhone。上方已隐藏的内容，息屏时也不会显示。", "Applies while the Always-On display is dimmed and ends when the screen wakes. Requires an iPhone with Always On. Anything hidden above stays hidden."))
        }
    }

    private func alwaysOnPicker(_ title: String, selection: Binding<AlwaysOnStyle>) -> some View {
        Picker(title, selection: selection) {
            ForEach(AlwaysOnStyle.allCases) { style in
                Text(style.title(language: appSettings.language)).tag(style)
            }
        }
    }

    private var widgetAndWatchSection: some View {
        Section {
            Toggle(text.localized("Widget 显示下一节课", "Widget Shows Next Course"), isOn: widgetShowsNextCourseBinding)
            Toggle(text.localized("Widget 显示下一事件", "Widget Shows Next Event"), isOn: widgetShowsNextEventBinding)
            Toggle(text.localized("Widget 显示地点", "Widget Shows Location"), isOn: $appSettings.widgetShowsLocation)
            Toggle(text.localized("Widget 显示教师", "Widget Shows Instructor"), isOn: $appSettings.widgetShowsInstructor)
            Toggle(text.localized("只显示当日日程", "Only Show Today's Schedule"), isOn: $appSettings.widgetOnlyShowsToday)

            Stepper(value: $appSettings.widgetDurationEventAdvancePercentage, in: 0...100, step: 5) {
                LabeledContent(text.localized("持续课程/事件切换阈值", "Timed Course/Event Switch Threshold")) {
                    Text("\(appSettings.widgetDurationEventAdvancePercentage)%")
                }
            }

            Stepper(value: $appSettings.widgetPointEventGraceMinutes, in: 0...120) {
                LabeledContent(text.localized("时间点事件保留", "Point Event Hold")) {
                    Text(minuteText(appSettings.widgetPointEventGraceMinutes))
                }
            }

            Picker(text.localized("Apple Watch 同步范围", "Apple Watch Sync Scope"), selection: $appSettings.watchSyncScope) {
                ForEach(WatchSyncScope.allCases) { scope in
                    Text(scope.title(language: appSettings.language)).tag(scope)
                }
            }

            LabeledContent(text.localized("上次同步", "Last Sync")) {
                Text(syncController.lastSyncDate.map(text.abbreviatedDateTime) ?? text.localized("暂无", "None"))
            }

            LabeledContent(text.localized("同步状态", "Sync Status")) {
                Text(syncController.debugStatus)
            }

            Button {
                store.syncToWatch()
            } label: {
                Label(text.localized("手动重新同步", "Resync Now"), systemImage: "arrow.triangle.2.circlepath")
            }
        } header: {
            Text(text.localized("Widget 与 Apple Watch", "Widget & Apple Watch"))
        } footer: {
            Text(text.localized("开启“只显示当日日程”后，当天没有可显示项目时会显示今日无剩余日程；关闭后会继续显示明天或之后的日程。持续课程或事件会在开始后达到设定百分比时切到下一项；没有结束时间的时间点事件会在设定分钟数后切到下一项。", "When Only Show Today's Schedule is on, empty widgets show that today has no remaining schedule. When off, widgets continue to tomorrow or later items. Timed courses or events switch after the chosen percentage has elapsed. Point events without an end time switch after the chosen number of minutes."))
        }
        .onChange(of: appSettings.watchSyncScope) { _, _ in
            store.syncToWatch()
        }
    }

    private var calendarSection: some View {
        Section {
            Toggle(text.localized("同步课程名称和事件到系统日历", "Sync Courses & Events to Calendar"), isOn: Binding {
                appSettings.syncCourseEventsToSystemCalendar
            } set: { enabled in
                if enabled {
                    appSettings.syncCourseEventsToSystemCalendar = true
                } else {
                    isConfirmingCalendarCleanup = true
                }
            })
            .confirmationDialog(text.localized("关闭日历同步？", "Turn Off Calendar Sync?"),
                                isPresented: $isConfirmingCalendarCleanup, titleVisibility: .visible) {
                Button(text.localized("关闭并保留历史记录", "Turn Off and Keep History")) {
                    turnOffCalendarSync(.keepHistory)
                }
                Button(text.localized("关闭并移除全部已同步项目", "Turn Off and Remove All Synced Items"), role: .destructive) {
                    turnOffCalendarSync(.removeAll)
                }
                Button(text.cancelButton, role: .cancel) {}
            } message: {
                Text(text.localized("保留历史记录会移除正在进行和未来的同步项目。App 内的课表不受影响。", "Keeping history removes ongoing and upcoming synced items. Your schedule in the app is unchanged."))
            }

            LabeledContent(text.localized("日历权限", "Calendar Permission")) {
                Text(calendarAuthorizationStatusText)
            }

            LabeledContent(text.localized("已同步项目", "Synced Items")) {
                Text("\(systemCalendarSyncController.syncedItemCount)")
            }

            if appSettings.syncCourseEventsToSystemCalendar {
                Button {
                    Task {
                        await systemCalendarSyncController.sync(catalog: store.catalog)
                    }
                } label: {
                    Label(text.localized("立即同步到日历", "Sync Calendar Now"), systemImage: "arrow.triangle.2.circlepath")
                }
            } else if systemCalendarSyncController.authorizationStatus == .denied || systemCalendarSyncController.authorizationStatus == .restricted {
                Button {
                    openSystemSettings()
                } label: {
                    Label(text.localized("打开系统日历设置", "Open System Calendar Settings"), systemImage: "gearshape")
                }
            }

            if let lastSyncDate = systemCalendarSyncController.lastSyncDate {
                LabeledContent(text.localized("上次日历同步", "Last Calendar Sync")) {
                    Text(text.abbreviatedDateTime(lastSyncDate))
                }
            }

            if let lastErrorMessage = systemCalendarSyncController.lastErrorMessage {
                LabeledContent(text.localized("日历同步错误", "Calendar Sync Error")) {
                    Text(lastErrorMessage)
                        .multilineTextAlignment(.trailing)
                }
            }
        } header: {
            Text(text.localized("系统日历", "System Calendar"))
        } footer: {
            Text(text.localized("开启后，课程和事件会同步到系统的 CourseMate 日历。日常同步会保留已经结束的项目。", "Courses and events sync to the CourseMate calendar. Regular sync keeps past entries."))
        }
    }

    private func turnOffCalendarSync(_ cleanup: CalendarSyncCleanup) {
        appSettings.syncCourseEventsToSystemCalendar = false
        systemCalendarSyncController.disableSync(cleanup: cleanup)
    }

    private var appearanceSection: some View {
        Section(text.localized("显示与外观", "Display & Appearance")) {
            Picker(text.localized("外观", "Appearance"), selection: $appSettings.appearanceMode) {
                ForEach(AppAppearanceMode.allCases) { mode in
                    Text(mode.title(language: appSettings.language)).tag(mode)
                }
            }

            Picker(text.localized("密度", "Density"), selection: $appSettings.courseBlockDensity) {
                ForEach(CourseBlockDensity.allCases) { density in
                    Text(density.title(language: appSettings.language)).tag(density)
                }
            }

            Toggle(text.localized("色盲友好配色", "Color-blind Friendly Palette"), isOn: $appSettings.usesColorBlindFriendlyPalette)
            Toggle(text.localized("课程块显示教师", "Show Instructor in Blocks"), isOn: $appSettings.courseBlockShowsInstructor)
            Toggle(text.localized("课程块显示地点", "Show Location in Blocks"), isOn: $appSettings.courseBlockShowsLocation)
            Toggle(text.localized("课程块显示时间范围", "Show Time Range in Blocks"), isOn: $appSettings.courseBlockShowsTimeRange)
        }
    }

    private var eventPreferenceSection: some View {
        Section(text.localized("事件管理偏好", "Event Preferences")) {
            Toggle(text.localized("隐藏已完成事件", "Hide Completed Events"), isOn: $appSettings.hidesCompletedEvents)
            Toggle(text.localized("事件显示在课表", "Show Events in Timetable"), isOn: $appSettings.globallyShowsEventsInTimetable)
            Toggle(text.localized("事件显示在 Widget", "Show Events in Widget"), isOn: $appSettings.globallyShowsEventsInWidget)
            Toggle(text.localized("事件显示在 Apple Watch", "Show Events on Apple Watch"), isOn: $appSettings.globallyShowsEventsOnWatch)
        }
    }

    private var aboutSection: some View {
        Section(text.localized("关于与维护", "About & Maintenance")) {
            LabeledContent(text.localized("版本", "Version")) {
                Text(appVersionText)
            }

            LabeledContent(text.localized("隐私说明", "Privacy")) {
                Text(text.localized("课程数据保存在本机 App Group。", "Course data is stored locally in the App Group."))
                    .multilineTextAlignment(.trailing)
            }

            LabeledContent(text.localized("WatchConnectivity", "WatchConnectivity")) {
                Text(syncController.debugStatus)
            }

            LabeledContent(text.localized("作者", "Author")) {
                Text("someone-tokki")
            }

            Link(destination: URL(string: "https://github.com/someone-tokki/CourseMate")!) {
                Label("GitHub", systemImage: "link")
            }
        }
    }

    private var maintenanceSection: some View {
        Section {
            Button(role: .destructive) {
                isConfirmingReset = true
            } label: {
                Label(text.localized("重置设置", "Reset Settings"), systemImage: "arrow.counterclockwise")
            }
        }
    }

    private func hourText(_ hour: Int) -> String {
        String(format: "%02d:00", hour % 24)
    }

    private func minuteText(_ minutes: Int) -> String {
        if minutes == 0 {
            return text.localized("准时", "At time")
        }
        if minutes < 60 {
            return text.localized("\(minutes) 分钟", "\(minutes) min")
        }
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if remainingMinutes == 0 {
            return text.localized("\(hours) 小时", "\(hours) hr")
        }
        return text.localized("\(hours) 小时 \(remainingMinutes) 分钟", "\(hours) hr \(remainingMinutes) min")
    }

    private var scheduleDisplaySummary: String {
        let visibleDays = appSettings.scheduleDayViewport.title(language: appSettings.language)
        return "\(visibleDays) · \(hourText(appSettings.scheduleStartHour))-\(hourText(appSettings.scheduleEndHour))"
    }

    private var appearanceSummary: String {
        "\(appSettings.appearanceMode.title(language: appSettings.language)) · \(appSettings.courseBlockDensity.title(language: appSettings.language))"
    }

    private var widgetWatchSummary: String {
        let widgetItems = [
            appSettings.widgetShowsNextCourse ? text.localized("下一节课", "Next Course") : nil,
            appSettings.widgetShowsNextEvent ? text.localized("下一事件", "Next Event") : nil
        ].compactMap { $0 }.joined(separator: " + ")
        let widgetSummary = widgetItems.isEmpty ? text.localized("下一节课", "Next Course") : widgetItems
        return "\(widgetSummary) · \(appSettings.watchSyncScope.title(language: appSettings.language))"
    }

    private var eventPreferenceSummary: String {
        let visibleSurfaces = [
            appSettings.globallyShowsEventsInTimetable ? text.localized("课表", "Timetable") : nil,
            appSettings.globallyShowsEventsInWidget ? "Widget" : nil,
            appSettings.globallyShowsEventsOnWatch ? "Watch" : nil
        ].compactMap { $0 }

        if visibleSurfaces.isEmpty {
            return text.localized("不在其他位置显示事件", "Events hidden from surfaces")
        }

        return visibleSurfaces.joined(separator: " · ")
    }

    private var appVersionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "v\(version ?? "1.1.0")"
    }

    private var notificationStatusText: String {
        switch notificationScheduler.authorizationStatus {
        case .notDetermined:
            return text.localized("未请求", "Not Requested")
        case .denied:
            return text.localized("已拒绝", "Denied")
        case .authorized:
            return text.localized("已允许", "Allowed")
        case .provisional:
            return text.localized("临时允许", "Provisional")
        case .ephemeral:
            return text.localized("本次允许", "Ephemeral")
        @unknown default:
            return text.localized("未知", "Unknown")
        }
    }

    private var calendarAuthorizationStatusText: String {
        switch systemCalendarSyncController.authorizationStatus {
        case .notDetermined:
            return text.localized("未请求", "Not Requested")
        case .restricted:
            return text.localized("受限制", "Restricted")
        case .denied:
            return text.localized("已拒绝", "Denied")
        case .authorized:
            return text.localized("已允许", "Allowed")
        case .fullAccess:
            return text.localized("完全访问", "Full Access")
        case .writeOnly:
            return text.localized("仅写入", "Write Only")
        @unknown default:
            return text.localized("未知", "Unknown")
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func reloadWidgets() {
        WidgetRefresh.request()
    }
}
