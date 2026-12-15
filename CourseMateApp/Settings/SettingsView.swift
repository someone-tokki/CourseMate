import SharedCourseKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WidgetKit
import EventKit

struct SettingsView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var syncController: CourseCatalogSyncController
    @EnvironmentObject private var notificationScheduler: NotificationScheduler
    @EnvironmentObject private var systemCalendarSyncController: SystemCalendarSyncController
    @State private var isConfirmingReset = false
    @State private var isShowingCourseCSVImporter = false
    @State private var isShowingPastedCourseCSVImporter = false
    @State private var courseImportPreview: CourseImportPreview?
    @State private var importStatusMessage = ""
    @State private var isShowingImportStatus = false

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
                    NavigationLink {
                        DataBackupView()
                    } label: {
                        Label(text.localized("数据与备份", "Data & Backups"), systemImage: "externaldrive.badge.checkmark")
                    }
                }
                courseImportSection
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
            .alert(text.localized("课程导入", "Course Import"), isPresented: $isShowingImportStatus) {
                Button(text.doneButton, role: .cancel) {}
            } message: {
                Text(importStatusMessage)
            }
            .fileImporter(
                isPresented: $isShowingCourseCSVImporter,
                allowedContentTypes: [.commaSeparatedText, .plainText, .text],
                allowsMultipleSelection: false
            ) { result in
                handleCourseImportFile(result)
            }
            .sheet(item: $courseImportPreview) { preview in
                CourseImportPreviewView(preview: preview)
            }
            .sheet(isPresented: $isShowingPastedCourseCSVImporter) {
                CourseImportPasteView { csv in
                    handlePastedCourseCSV(csv)
                }
                .environmentObject(appSettings)
            }
            .onChange(of: appSettings.widgetShowsNextCourse) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.widgetShowsNextEvent) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.widgetShowsLocation) { _, _ in reloadWidgets() }
            .onChange(of: appSettings.widgetShowsInstructor) { _, _ in reloadWidgets() }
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

    private var courseImportSection: some View {
        Section {
            Button {
                UIPasteboard.general.string = CourseImportPrompt.timetableCSV
                showImportStatus(text.localized("已复制课程提取 Prompt。", "Course extraction prompt copied."))
            } label: {
                Label(text.localized("复制课程提取 Prompt", "Copy Course Extraction Prompt"), systemImage: "doc.on.doc")
            }

            Button {
                guard store.selectedSemester != nil else {
                    showImportStatus(text.localized("请先创建或选择一个学期，再导入课程。", "Create or select a semester before importing courses."))
                    return
                }
                isShowingCourseCSVImporter = true
            } label: {
                Label(text.localized("从 CSV 导入课程", "Import Courses from CSV"), systemImage: "square.and.arrow.down")
            }

            Button {
                guard store.selectedSemester != nil else {
                    showImportStatus(text.localized("请先创建或选择一个学期，再导入课程。", "Create or select a semester before importing courses."))
                    return
                }
                isShowingPastedCourseCSVImporter = true
            } label: {
                Label(text.localized("粘贴 CSV 内容导入", "Paste CSV Content"), systemImage: "doc.text")
            }
        } header: {
            Text(text.localized("课程导入", "Course Import"))
        } footer: {
            Text(text.localized("先复制 Prompt，让 AI 从课表截图、网页或 PDF 生成标准 CSV。若 AI 能生成文件，请选择 CSV 文件导入；若只能输出文字，请直接粘贴完整 CSV 内容。", "Copy the prompt first and ask an AI to turn a timetable screenshot, web page, or PDF into standard CSV. If it can create a file, import the CSV file. If it only returns text, paste the full CSV content."))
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

                Picker(text.localized("自动刷新提醒计划", "Auto Refresh Schedule"), selection: $appSettings.notificationRefreshInterval) {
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
            Text(text.localized("授权并启用提醒后，App 会按这里的规则为未来课程和事件创建本地通知，并定期刷新提醒计划；免打扰时段内的提醒不会被计划。", "After permission and reminders are enabled, the app schedules local notifications for upcoming courses and events and refreshes them periodically. Reminders inside quiet hours are skipped."))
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
            Toggle(text.localized("同步课程名称和事件到系统日历", "Sync Courses & Events to Calendar"), isOn: $appSettings.syncCourseEventsToSystemCalendar)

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
            Text(text.localized("开启系统日历同步后，App 会请求日历权限，并把未来课程和事件写入名为 CourseMate 的日历。", "When system calendar sync is enabled, the app asks for calendar permission and writes upcoming courses and events into a CourseMate calendar."))
        }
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
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func handleCourseImportFile(_ result: Result<[URL], Error>) {
        guard let semester = store.selectedSemester else {
            showImportStatus(text.localized("请先创建或选择一个学期，再导入课程。", "Create or select a semester before importing courses."))
            return
        }

        do {
            guard let url = try result.get().first else { return }
            let didStartAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if didStartAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: url)
            guard let csv = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
                showImportStatus(text.localized("无法读取文件编码。请导出为 UTF-8 CSV 后重试。", "Could not read the file encoding. Export as UTF-8 CSV and try again."))
                return
            }

            courseImportPreview = CourseImportParser.parse(csv, semester: semester, existing: store.coursesForSelectedSemester)
        } catch {
            showImportStatus(text.localized("无法读取 CSV 文件：\(error.localizedDescription)", "Could not read the CSV file: \(error.localizedDescription)"))
        }
    }

    private func handlePastedCourseCSV(_ csv: String) {
        guard let semester = store.selectedSemester else {
            showImportStatus(text.localized("请先创建或选择一个学期，再导入课程。", "Create or select a semester before importing courses."))
            return
        }

        let trimmed = csv.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showImportStatus(text.localized("请先粘贴 CSV 内容。", "Paste CSV content first."))
            return
        }

        isShowingPastedCourseCSVImporter = false
        courseImportPreview = CourseImportParser.parse(trimmed, semester: semester, existing: store.coursesForSelectedSemester)
    }

    private func showImportStatus(_ message: String) {
        importStatusMessage = message
        isShowingImportStatus = true
    }
}

private struct CourseImportPasteView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var csvText = ""

    let onImport: (String) -> Void

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $csvText)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 280)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text(text.localized("CSV 内容", "CSV Content"))
                } footer: {
                    Text(text.localized("粘贴 AI 输出的完整 CSV，包括第一行表头。", "Paste the full CSV from the AI, including the header row."))
                }
            }
            .navigationTitle(text.localized("粘贴 CSV", "Paste CSV"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text.cancelButton) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(text.localized("预览", "Preview")) {
                        onImport(csvText)
                    }
                    .disabled(csvText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
