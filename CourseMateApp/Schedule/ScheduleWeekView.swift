import SharedCourseKit
import SwiftUI

struct ScheduleWeekView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @State private var weekOffset = 0
    @State private var replacement: ReplacementClass?
    @State private var choices: TimetableWeek.Block?
    @State private var week = TimetableWeek(days: [], instances: [], hours: 8...22, calendar: .current)
    @State private var projected = false
    @State private var today = Date()
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingWeekPicker = false
    @State private var weekPickerDate = Date()
    @State private var committedHorizontalStretch: CGFloat = 1
    @State private var activeHorizontalStretch: CGFloat = 1

    let onCourseSelected: (UUID) -> Void
    let onEventSelected: (UUID) -> Void

    init(
        onCourseSelected: @escaping (UUID) -> Void = { _ in },
        onEventSelected: @escaping (UUID) -> Void = { _ in }
    ) {
        self.onCourseSelected = onCourseSelected
        self.onEventSelected = onEventSelected
    }

    private var displayedWeekdays: [Weekday] {
        guard appSettings.showsWeekends else {
            return [.monday, .tuesday, .wednesday, .thursday, .friday]
        }

        switch appSettings.weekStart {
        case .monday:
            return Weekday.allCases
        case .sunday:
            return [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        }
    }

    private var defaultVisibleDayCount: Int {
        min(displayedWeekdays.count, appSettings.scheduleDayViewport.rawValue)
    }

    private var defaultStartHour: Int {
        appSettings.scheduleStartHour
    }

    private var defaultEndHour: Int {
        appSettings.scheduleEndHour
    }

    private var hourHeight: CGFloat {
        appSettings.courseBlockDensity == .compact ? 58 : 72
    }

    private let timeColumnWidth: CGFloat = 52
    private var headerHeight: CGFloat {
        appSettings.courseBlockDensity == .compact ? 58 : 66
    }

    private let minimumDayWidth: CGFloat = 48
    private let horizontalStretchRange: ClosedRange<CGFloat> = 1...2.8
    private let contentTopAnchorID = "schedule-content-top"

    private var hourMarks: [Int] {
        Array(visibleStartHour...visibleEndHour)
    }

    private var text: AppText {
        appSettings.text
    }

    private var scheduleHeight: CGFloat {
        headerHeight + hourHeight * CGFloat(visibleEndHour - visibleStartHour)
    }

    private var calendar: Calendar {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = appSettings.weekStart.weekday.rawValue
        return calendar
    }

    private var weekAnchorDate: Date {
        calendar.date(byAdding: .weekOfYear, value: weekOffset, to: today) ?? today
    }

    private var weekDays: [Date] {
        let interval = CourseSchedule.weekInterval(containing: weekAnchorDate, calendar: calendar)
        let allDays = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
        let displayedRawValues = Set(displayedWeekdays.map(\.rawValue))
        return allDays.filter { displayedRawValues.contains(calendar.component(.weekday, from: $0)) }
    }

    private struct WeekInput: Equatable {
        let days: [Date]
        let catalog: CourseCatalog
        let hours: ClosedRange<Int>
        let showsEvents: Bool
        let hidesCompleted: Bool
        let examWeeks: [ExamWeekRange]
        let calendar: Calendar
    }

    private var weekInput: WeekInput {
        WeekInput(days: weekDays, catalog: store.catalog, hours: defaultStartHour...defaultEndHour,
                  showsEvents: appSettings.globallyShowsEventsInTimetable,
                  hidesCompleted: appSettings.hidesCompletedEvents, examWeeks: appSettings.examWeeks, calendar: calendar)
    }

    private func project(_ input: WeekInput) -> TimetableWeek {
        let instances = CourseSchedule.instances(
            inWeekContaining: weekAnchorDate,
            catalog: input.catalog, calendar: input.calendar, includeCompletedEvents: !input.hidesCompleted
        ).filter { item in
            if case .event = item.source { return input.showsEvents }
            return shouldShowCourseInstanceDuringExamWeek(item)
        }
        return TimetableWeek(days: input.days, instances: instances, hours: input.hours, calendar: input.calendar)
    }

    private var visibleStartHour: Int { week.firstHour }
    private var visibleEndHour: Int { week.lastHour }

    private var scrollSettingsKey: String {
        [
            "\(appSettings.initialScrollTarget.rawValue)",
            "\(appSettings.scheduleStartHour)",
            "\(appSettings.scheduleEndHour)",
            "\(appSettings.weekStart.rawValue)",
            "\(appSettings.showsWeekends)",
            "\(appSettings.scheduleDayViewport.rawValue)"
        ].joined(separator: "|")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                weekSwitcherBar
                if week.isEmpty, let semester = store.catalog.activeSemester, !store.catalog.visibleCoursesForActiveSemester.isEmpty,
                   let first = weekDays.first, let last = weekDays.last,
                   first > semester.endsOn || last < calendar.startOfDay(for: semester.startsOn) {
                    Button {
                        let start = semester.schoolCalendar(using: calendar).startOfDay(for: semester.startsOn)
                        let next = CourseSchedule.nextCourse(after: start, catalog: store.catalog, calendar: calendar, includeEvents: false)
                        selectWeek(containing: next?.startDate ?? start)
                    } label: {
                        Label(text.localized("查看学期课程", "Go to semester") + " · " + text.dateRange(semester.startsOn, semester.endsOn, zone: semester.schoolCalendar().timeZone), systemImage: "calendar")
                            .font(.footnote).frame(minHeight: 44)
                    }
                }

                if projected {
                    timetableGrid
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: weekInput, initial: true) { _, input in
                week = project(input)
                projected = true
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { today = Date() } }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = Date() }
            .confirmationDialog(text.localized("选择要编辑的日程", "Select an item"), isPresented: Binding(
                get: { choices != nil }, set: { if !$0 { choices = nil } }
            ), titleVisibility: .visible, presenting: choices) { block in
                ForEach(block.items) { item in
                    Button(choiceTitle(item)) { select(item) }
                }
                Button(text.cancelButton, role: .cancel) {}
            }
            .sheet(item: $replacement) { item in
                ReplacementClassEditorView(
                    replacementClass: item,
                    semester: store.catalog.semesters.first { $0.id == item.semesterID },
                    courses: store.catalog.courses.filter { $0.semesterID == item.semesterID }
                ) { store.upsertReplacementClass($0) } onDelete: { store.deleteReplacementClass(item) }
            }
            .sheet(isPresented: $isShowingWeekPicker) {
                WeekPickerSheet(
                    selection: $weekPickerDate,
                    onToday: {
                        weekPickerDate = Date()
                    },
                    onDone: {
                        selectWeek(containing: weekPickerDate)
                        isShowingWeekPicker = false
                    }
                )
                .environmentObject(appSettings)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var timetableGrid: some View {
        GeometryReader { proxy in
            let baseDayWidth = max(
                minimumDayWidth,
                (proxy.size.width - timeColumnWidth) / CGFloat(defaultVisibleDayCount)
            )
            let dayWidth = baseDayWidth * horizontalStretch
            let scheduleWidth = timeColumnWidth + dayWidth * CGFloat(displayedWeekdays.count)

            ScrollViewReader { scrollProxy in
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        grid(dayWidth: dayWidth, scheduleWidth: scheduleWidth)
                        courseBlocks(dayWidth: dayWidth)
                    }
                    .frame(width: scheduleWidth, height: scheduleHeight)
                    .id(contentTopAnchorID)
                    .overlay { pinnedAxes(dayWidth: dayWidth, scheduleWidth: scheduleWidth) }
                    .simultaneousGesture(horizontalStretchGesture)
                }
                .coordinateSpace(name: "timetable")
                .background(Color(.systemGroupedBackground))
                .modifier(WeekScrollTarget(
                    key: "\(weekOffset)|\(visibleStartHour)|\(scrollSettingsKey)",
                    point: initialScrollPoint(dayWidth: dayWidth),
                    viewport: proxy.size, contentSize: CGSize(width: scheduleWidth, height: scheduleHeight),
                    proxy: scrollProxy, gridID: contentTopAnchorID
                ))
            }
        }
    }

    private var weekSwitcherBar: some View {
        HStack(spacing: 10) {
            Button {
                changeWeek(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(text.previousWeekAccessibility)

            Button {
                weekPickerDate = weekAnchorDate
                isShowingWeekPicker = true
            } label: {
                HStack(spacing: 8) {
                    VStack(spacing: 2) {
                        Text(navigationTitle)
                            .font(.headline.weight(.semibold))
                            .lineLimit(1)
                        Text(weekRangeText)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Image(systemName: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .minimumScaleFactor(0.82)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text.chooseWeekAccessibility)

            if weekOffset != 0 {
                Button {
                    returnToCurrentWeek()
                } label: {
                    Text(text.todayButton)
                        .font(.callout.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            Button {
                changeWeek(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.headline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(text.nextWeekAccessibility)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(.separator).opacity(0.45))
                .frame(height: 0.5)
        }
        .contentShape(Rectangle())
        .highPriorityGesture(weekSwipeGesture)
    }

    private var navigationTitle: String {
        text.weekScheduleTitle(for: weekOffset, weekRangeText: weekRangeText)
    }

    private var horizontalStretch: CGFloat {
        clampedHorizontalStretch(committedHorizontalStretch * activeHorizontalStretch)
    }

    private func clampedHorizontalStretch(_ value: CGFloat) -> CGFloat {
        min(max(value, horizontalStretchRange.lowerBound), horizontalStretchRange.upperBound)
    }

    private func updateHorizontalStretchPreview(scale: CGFloat) {
        activeHorizontalStretch = clampedHorizontalStretch(committedHorizontalStretch * scale) / committedHorizontalStretch
    }

    private func commitHorizontalStretch(scale: CGFloat) {
        committedHorizontalStretch = clampedHorizontalStretch(committedHorizontalStretch * scale)
        activeHorizontalStretch = 1
    }

    private var horizontalStretchGesture: some Gesture {
        MagnificationGesture(minimumScaleDelta: 0.01)
            .onChanged { scale in
                updateHorizontalStretchPreview(scale: scale)
            }
            .onEnded { scale in
                commitHorizontalStretch(scale: scale)
            }
    }

    private var weekRangeText: String {
        guard let firstDay = weekDays.first, let lastDay = weekDays.last else { return "" }
        return text.weekRange(firstDay, lastDay)
    }

    private func pinnedAxes(dayWidth: CGFloat, scheduleWidth: CGFloat) -> some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .named("timetable")).origin
            let x = max(0, -origin.x)
            let y = max(0, -origin.y)
            ZStack(alignment: .topLeading) {
                Color(.systemBackground).frame(width: timeColumnWidth, height: scheduleHeight)
                ForEach(hourMarks, id: \.self) { hour in
                    Text(String(format: "%02d:00", hour % 24))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: timeColumnWidth - 6, alignment: .trailing)
                        .offset(y: headerHeight + CGFloat(hour - visibleStartHour) * hourHeight + (hour == visibleEndHour ? -16 : 2))
                }
            }
            .overlay(alignment: .trailing) { Rectangle().fill(Color(.separator).opacity(0.45)).frame(width: 0.5) }
            .offset(x: x)

            HStack(spacing: 0) {
                Color.clear.frame(width: timeColumnWidth)
                ForEach(weekDays, id: \.self) { day in
                    dayHeader(day).frame(width: dayWidth, height: headerHeight)
                }
            }
            .frame(width: scheduleWidth, height: headerHeight)
            .background(Color(.systemBackground))
            .overlay(alignment: .bottom) { Divider() }
            .offset(y: y)
            Color(.systemBackground)
                .frame(width: timeColumnWidth, height: headerHeight)
                .offset(x: x, y: y)
        }
    }

    private func grid(dayWidth: CGFloat, scheduleWidth: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color(.systemBackground)

            ForEach(Array(weekDays.enumerated()), id: \.offset) { index, day in
                dayColumnCalendarMark(for: day, dayWidth: dayWidth)
                    .offset(x: timeColumnWidth + CGFloat(index) * dayWidth)
            }

            ForEach(hourMarks, id: \.self) { hour in
                let index = hour - visibleStartHour
                Rectangle()
                    .fill(Color(.separator).opacity(0.45))
                    .frame(width: scheduleWidth, height: 0.5)
                    .offset(y: headerHeight + CGFloat(index) * hourHeight)
            }

            ForEach(0...displayedWeekdays.count, id: \.self) { index in
                Rectangle()
                    .fill(Color(.separator).opacity(index == 0 ? 0.7 : 0.35))
                    .frame(width: 0.5, height: scheduleHeight)
                    .offset(x: timeColumnWidth + CGFloat(index) * dayWidth)
            }
        }
    }

    private func initialScrollPoint(dayWidth: CGFloat) -> CGPoint {
        let target = weekOffset == 0 ? appSettings.initialScrollTarget : .defaultStart
        let x = target == .defaultStart ? 0 : todayAnchorX(dayWidth: dayWidth) - timeColumnWidth
        let y = target == .currentTime ? currentTimeOffsetY : CGFloat(defaultStartHour - visibleStartHour) * hourHeight
        return CGPoint(x: max(0, x), y: max(0, y))
    }

    private func todayAnchorX(dayWidth: CGFloat) -> CGFloat {
        guard let todayColumn = columnIndex(for: Date()) else { return 0 }
        return timeColumnWidth + CGFloat(todayColumn) * dayWidth
    }

    private var currentTimeOffsetY: CGFloat {
        let now = Date()
        let minutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let clampedMinutes = min(max(minutes, visibleStartHour * 60), visibleEndHour * 60)
        return CGFloat(clampedMinutes - visibleStartHour * 60) / 60 * hourHeight
    }

    private var weekSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) > abs(vertical), abs(horizontal) > 54 else { return }

                if horizontal < 0 {
                    changeWeek(by: 1)
                } else {
                    changeWeek(by: -1)
                }
            }
    }

    private func changeWeek(by value: Int) {
        withAnimation(.snappy(duration: 0.22)) {
            weekOffset += value
        }
    }

    private func returnToCurrentWeek() {
        withAnimation(.snappy(duration: 0.22)) {
            weekOffset = 0
            weekPickerDate = Date()
        }
    }

    private func selectWeek(containing date: Date) {
        let currentWeekStart = CourseSchedule.weekInterval(containing: Date(), calendar: calendar).start
        let selectedWeekStart = CourseSchedule.weekInterval(containing: date, calendar: calendar).start
        let dayDifference = calendar.dateComponents([.day], from: currentWeekStart, to: selectedWeekStart).day ?? 0

        withAnimation(.snappy(duration: 0.22)) {
            weekOffset = dayDifference / 7
        }
    }

    private func courseBlocks(dayWidth: CGFloat) -> some View {
        ForEach(week.blocks(dayWidth: dayWidth, hourHeight: hourHeight)) { block in
            let item = block.items[0]
            let grouped = block.items.count > 1
            Button {
                if grouped { choices = block } else { select(item) }
            } label: {
                Group {
                    if grouped {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("\(block.items.count)", systemImage: "square.stack.3d.up")
                                .font(.caption.bold())
                            Text(block.items.map(\.course.name).joined(separator: " · "))
                                .font(.caption2).lineLimit(block.frame.height < 55 ? 1 : 3)
                        }
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .foregroundStyle(Color.accentColor)
                        .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
                    } else {
                        CourseBlock(instance: item, blockHeight: block.frame.height)
                    }
                }
                .frame(width: block.frame.width, height: block.frame.height)
                .clipped()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(grouped ? block.items.map(choiceTitle).joined(separator: ", ") : blockAccessibilityLabel(for: item))
            .accessibilityIdentifier(grouped ? "schedule.group.\(block.column)" : "schedule.item.\(item.id)")
            .contextMenu {
                if grouped {
                    ForEach(block.items) { entry in
                        Menu(choiceTitle(entry)) { scheduleBlockContextMenu(for: entry) }
                    }
                } else {
                    scheduleBlockContextMenu(for: item)
                }
            }
            .offset(x: timeColumnWidth + block.frame.minX, y: headerHeight + block.frame.minY)
        }
    }

    private func choiceTitle(_ item: ScheduledCourseInstance) -> String {
        let time = item.startDate.formatted(date: .omitted, time: .shortened)
        let location = item.course.location.isEmpty ? "" : " · " + item.course.location
        return time + " " + item.course.name + location
    }

    private func dayHeader(_ date: Date) -> some View {
        let weekday = Weekday(rawValue: calendar.component(.weekday, from: date)) ?? .monday
        let isToday = calendar.isDateInToday(date)
        let indicators = calendarIndicators(on: date)

        return VStack(spacing: 3) {
            Text(weekday.shortTitle(language: appSettings.language))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(calendar.component(.day, from: date))")
                .font(.headline.weight(.semibold))
                .foregroundStyle(isToday ? .white : .primary)
                .frame(width: 28, height: 28)
                .background(isToday ? Color.accentColor : Color.clear, in: Circle())
            dayHeaderIndicatorDots(indicators).frame(height: 13)
        }
        .padding(.vertical, 2)
        .background(Color(.systemBackground))
        .accessibilityHint(indicators.map(\.title).joined(separator: ", "))
    }

    private func dayColumnCalendarMark(for date: Date, dayWidth: CGFloat) -> some View {
        let indicators = calendarIndicators(on: date)

        return ZStack(alignment: .top) {
            if let primary = indicators.first {
                primary.color
                    .opacity(0.045)
                    .frame(width: dayWidth, height: max(0, scheduleHeight - headerHeight))
                    .offset(y: headerHeight)
            }

            if !indicators.isEmpty {
                HStack(spacing: 0) {
                    ForEach(indicators) { indicator in
                        indicator.color
                    }
                }
                .frame(width: dayWidth, height: 3)
                .offset(y: headerHeight)
            }
        }
        .frame(width: dayWidth, height: scheduleHeight, alignment: .top)
        .allowsHitTesting(false)
    }

    private func dayHeaderIndicatorDots(_ indicators: [TimetableCalendarIndicator]) -> some View {
        HStack(spacing: 2) {
            ForEach(indicators) { indicator in
                Image(systemName: indicator.systemImage)
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 13, height: 13)
                    .background(indicator.color, in: Circle())
                    .accessibilityLabel(indicator.title)
            }
        }
    }

    private func calendarIndicators(on date: Date) -> [TimetableCalendarIndicator] {
        // Match the date printed on this column against school calendar dates.
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let calendar = store.catalog.activeSemester?.schoolCalendar(using: self.calendar) ?? self.calendar
        guard let day = calendar.date(from: components) else { return [] }
        var indicators: [TimetableCalendarIndicator] = []

        if appSettings.holidayDates.contains(where: { calendar.isDate($0.date, inSameDayAs: day) }) {
            indicators.append(
                TimetableCalendarIndicator(
                    kind: .holiday,
                    title: text.localized("停课日", "No Class Day"),
                    systemImage: "exclamationmark",
                    color: .red
                )
            )
        }

        if appSettings.makeUpDates.contains(where: { calendar.isDate($0.date, inSameDayAs: day) }) {
            indicators.append(
                TimetableCalendarIndicator(
                    kind: .makeUp,
                    title: text.localized("补课日", "Make-up Day"),
                    systemImage: "plus",
                    color: .orange
                )
            )
        }

        if let examWeek = appSettings.examWeeks.first(where: { contains(day, in: $0) }) {
            let title = examWeek.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            indicators.append(
                TimetableCalendarIndicator(
                    kind: .exam,
                    title: title?.isEmpty == false ? title! : text.localized("考试周", "Exam Week"),
                    systemImage: "clock.fill",
                    color: .purple
                )
            )
        }

        return indicators
    }

    private func contains(_ date: Date, in examWeek: ExamWeekRange) -> Bool {
        let calendar = store.catalog.activeSemester?.schoolCalendar(using: self.calendar) ?? self.calendar
        let day = calendar.startOfDay(for: date)
        let start = calendar.startOfDay(for: min(examWeek.startsOn, examWeek.endsOn))
        let end = calendar.startOfDay(for: max(examWeek.startsOn, examWeek.endsOn))
        return day >= start && day <= end
    }

    private func shouldShowCourseInstanceDuringExamWeek(_ instance: ScheduledCourseInstance) -> Bool {
        guard let examWeek = appSettings.examWeeks.first(where: { contains(instance.startDate, in: $0) }) else {
            return true
        }
        return examWeek.showsCourses
    }

    private func columnIndex(for date: Date) -> Int? {
        weekDays.firstIndex { calendar.isDate(date, inSameDayAs: $0) }
    }

    private func select(_ instance: ScheduledCourseInstance) {
        switch instance.source {
        case .event(let event, _): onEventSelected(event.id)
        case .replacement(let item): replacement = item
        case .recurring: onCourseSelected(instance.course.id)
        }
    }

    private func blockAccessibilityLabel(for instance: ScheduledCourseInstance) -> String {
        if case .event(let event, _) = instance.source {
            return text.editEventAccessibility(event.title)
        }
        if case .replacement = instance.source {
            return text.editReplacementClassTitle + " " + instance.course.name
        }
        return text.editCourseAccessibility(instance.course.name)
    }

    @ViewBuilder
    private func scheduleBlockContextMenu(for instance: ScheduledCourseInstance) -> some View {
        Button {
            select(instance)
        } label: {
            Label(text.editAction, systemImage: "pencil")
        }

        if case .event(let event, _) = instance.source {
            Button {
                store.setEventCompleted(event, isCompleted: !event.isCompleted)
            } label: {
                Label(
                    event.isCompleted ? text.markEventPendingAction : text.markEventCompletedAction,
                    systemImage: event.isCompleted ? "circle" : "checkmark.circle"
                )
            }

            Button(role: .destructive) {
                store.pendingDeletion = .event(event)
            } label: {
                Label(text.deleteEventLabel, systemImage: "trash")
            }
        } else if case .replacement(let item) = instance.source {
            Button(role: .destructive) {
                store.pendingDeletion = .replacement(item)
            } label: {
                Label(text.deleteReplacementClassLabel, systemImage: "trash")
            }
        } else {
            Button {
                store.toggleCourseVisibility(instance.course, isVisible: false)
            } label: {
                Label(text.hideCourseFromScheduleAction, systemImage: "eye.slash")
            }
        }
    }
}

private struct WeekScrollTarget: ViewModifier {
    let key: String
    let point: CGPoint
    let viewport: CGSize
    let contentSize: CGSize
    let proxy: ScrollViewProxy
    let gridID: String
    @State private var previousKey: String?

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.modifier(WeekScrollPosition(key: key, point: point))
        } else {
            content.onChange(of: key, initial: true) { _, value in
                guard previousKey != value else { return }
                previousKey = value
                let anchor = UnitPoint(
                    x: min(1, point.x / max(1, contentSize.width - viewport.width)),
                    y: min(1, point.y / max(1, contentSize.height - viewport.height))
                )
                DispatchQueue.main.async { proxy.scrollTo(gridID, anchor: anchor) }
            }
        }
    }
}

@available(iOS 18, *)
private struct WeekScrollPosition: ViewModifier {
    let key: String
    let point: CGPoint
    @State private var position = ScrollPosition()
    @State private var previousKey: String?

    func body(content: Content) -> some View {
        content.scrollPosition($position)
            .onChange(of: key, initial: true) { _, value in
                guard previousKey != value else { return }
                previousKey = value
                position.scrollTo(point: point)
            }
    }
}

private struct TimetableCalendarIndicator: Identifiable {
    enum Kind: String {
        case holiday
        case makeUp
        case exam
    }

    let kind: Kind
    let title: String
    let systemImage: String
    let color: Color

    var id: String {
        kind.rawValue
    }
}

private struct WeekPickerSheet: View {
    @EnvironmentObject private var appSettings: AppSettings
    @Binding var selection: Date
    let onToday: () -> Void
    let onDone: () -> Void

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 6) {
                DatePicker(text.datePickerTitle, selection: $selection, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(.horizontal)

                Spacer(minLength: 0)
            }
            .navigationTitle(text.selectWeekTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text.todayButton) {
                        onToday()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(text.doneButton) {
                        onDone()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

private struct CourseBlock: View {
    @EnvironmentObject private var appSettings: AppSettings
    let instance: ScheduledCourseInstance
    let blockHeight: CGFloat

    private var accentColor: Color {
        if appSettings.usesColorBlindFriendlyPalette {
            return Color.accessibleCourseColor(for: instance.course.id)
        }
        return Color(hex: instance.course.colorHex)
    }

    private var isEvent: Bool {
        if case .event = instance.source {
            return true
        }
        return false
    }

    private var isShortBlock: Bool {
        blockHeight < 70
    }

    private var showsLocation: Bool {
        appSettings.courseBlockShowsLocation && blockHeight >= 78 && !instance.course.location.isEmpty
    }

    private var showsInstructor: Bool {
        appSettings.courseBlockShowsInstructor && blockHeight >= 96 && !instance.course.instructor.isEmpty && !isEvent
    }

    private var verticalPadding: CGFloat {
        appSettings.courseBlockDensity == .compact ? 5 : 7
    }

    private var titleFontSize: CGFloat {
        if appSettings.courseBlockDensity == .compact {
            return isShortBlock ? 10 : 11
        }
        return isShortBlock ? 11 : 12
    }

    private var detailFontSize: CGFloat {
        appSettings.courseBlockDensity == .compact ? 9 : 10
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isShortBlock ? 1 : 3) {
            if case .event(_, let category) = instance.source {
                Text(category.name)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(accentColor)
            } else if case .replacement = instance.source {
                Text(appSettings.text.extraClassBadge)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(accentColor)
            }

            Text(instance.course.name)
                .font(.system(size: titleFontSize, weight: .semibold, design: .rounded))
                .lineLimit(isShortBlock ? 1 : 2)
                .minimumScaleFactor(0.78)
                .strikethrough(isCompletedEvent)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if appSettings.courseBlockShowsTimeRange {
                Text(timeRange)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .foregroundStyle(.secondary)
            }

            if showsLocation {
                Text(instance.course.location)
                    .font(.system(size: detailFontSize, weight: .medium, design: .rounded))
                    .lineLimit(blockHeight >= 108 ? 2 : 1)
                    .minimumScaleFactor(0.76)
                    .foregroundStyle(.primary.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if showsInstructor {
                Text(instance.course.instructor)
                    .font(.system(size: detailFontSize, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, verticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(accentColor.opacity(isEvent ? 0.09 : 0.16), in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(isEvent ? accentColor.opacity(0.35) : accentColor.opacity(0.75))
                .frame(width: isEvent ? 2 : 3)
                .padding(.vertical, 7)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    accentColor.opacity(isCompletedEvent ? 0.34 : (isEvent ? 0.88 : 0.68)),
                    style: StrokeStyle(lineWidth: isEvent ? 1.4 : 1, dash: isEvent ? [4, 3] : [])
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .opacity(isCompletedEvent ? 0.58 : 1)
    }

    private var timeRange: String {
        if case .event(let event, _) = instance.source, event.endsAt == nil {
            return timeText(for: instance.startDate)
        }

        return "\(timeText(for: instance.startDate))-\(timeText(for: instance.endDate))"
    }

    private func timeText(for date: Date) -> String {
        let components = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    private var isCompletedEvent: Bool {
        if case .event(let event, _) = instance.source {
            return event.isCompleted
        }
        return false
    }
}

extension Color {
    static func accessibleCourseColor(for id: UUID) -> Color {
        let palette = [
            "#0072B2", "#D55E00", "#009E73", "#CC79A7",
            "#E69F00", "#56B4E9", "#F0E442", "#000000"
        ]
        let index = Int(id.uuidString.utf8.reduce(UInt8(0)) { ($0 &* 31) &+ $1 }) % palette.count
        return Color(hex: palette[index])
    }

    init(hex: String) {
        let trimmed = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var integer: UInt64 = 0
        Scanner(string: trimmed).scanHexInt64(&integer)

        let red: UInt64
        let green: UInt64
        let blue: UInt64

        switch trimmed.count {
        case 6:
            red = (integer & 0xFF0000) >> 16
            green = (integer & 0x00FF00) >> 8
            blue = integer & 0x0000FF
        default:
            red = 47
            green = 128
            blue = 237
        }

        self.init(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: 1
        )
    }
}
