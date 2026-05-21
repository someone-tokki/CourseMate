import SharedCourseKit
import SwiftUI
import UIKit

struct ScheduleWeekView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @State private var weekOffset = 0
    @State private var isShowingWeekPicker = false
    @State private var weekPickerDate = Date()
    @State private var committedHorizontalStretch: CGFloat = 1
    @State private var activeHorizontalStretch: CGFloat = 1
    @State private var horizontalStretchAnchor: UnitPoint = .topLeading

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
        appSettings.scheduleDayViewport.rawValue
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
    private let defaultStartHourAnchorID = "schedule-default-start-hour"
    private let currentTimeAnchorID = "schedule-current-time"
    private let todayAnchorID = "schedule-today"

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
        calendar.date(byAdding: .weekOfYear, value: weekOffset, to: Date()) ?? Date()
    }

    private var weekDays: [Date] {
        let interval = CourseSchedule.weekInterval(containing: weekAnchorDate, calendar: calendar)
        let allDays = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
        let displayedRawValues = Set(displayedWeekdays.map(\.rawValue))
        return allDays.filter { displayedRawValues.contains(calendar.component(.weekday, from: $0)) }
    }

    private var instances: [ScheduledCourseInstance] {
        CourseSchedule.instances(inWeekContaining: weekAnchorDate, catalog: store.catalog, calendar: calendar)
            .filter { instance in
                if case .event = instance.source {
                    return appSettings.globallyShowsEventsInTimetable
                }
                return shouldShowCourseInstanceDuringExamWeek(instance)
            }
    }

    private var visibleStartHour: Int {
        let earliestMinute = instances.map(startMinuteInDisplayDay(for:)).min() ?? (defaultStartHour * 60)
        return max(0, min(defaultStartHour, earliestMinute / 60))
    }

    private var visibleEndHour: Int {
        let latestMinute = instances.map(endMinuteInDisplayDay(for:)).max() ?? (defaultEndHour * 60)
        let clampedLatestMinute = min(max(latestMinute, 0), 24 * 60)
        let latestHour = Int(ceil(Double(clampedLatestMinute) / 60.0))
        return min(24, max(defaultEndHour, latestHour))
    }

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
                                scrollAnchors(scheduleWidth: scheduleWidth, dayWidth: dayWidth)
                                grid(dayWidth: dayWidth, scheduleWidth: scheduleWidth)
                                courseBlocks(dayWidth: dayWidth)
                            }
                            .frame(width: scheduleWidth, height: scheduleHeight)
                            .overlay {
                                PinchGestureOverlay { scale, location in
                                    updateHorizontalStretchPreview(scale: scale, location: location, contentSize: CGSize(width: scheduleWidth, height: scheduleHeight))
                                } onEnded: { scale, location in
                                    commitHorizontalStretch(scale: scale, location: location, contentSize: CGSize(width: scheduleWidth, height: scheduleHeight))
                                }
                            }
                        }
                        .background(Color(.systemGroupedBackground))
                        .onAppear {
                            resetInitialScrollPosition(scrollProxy)
                        }
                        .onChange(of: weekOffset) { _, _ in
                            resetInitialScrollPosition(scrollProxy)
                        }
                        .onChange(of: scrollSettingsKey) { _, _ in
                            resetInitialScrollPosition(scrollProxy)
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .onDisappear {
                resetHorizontalStretch()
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

    private var weekSwitcherBar: some View {
        HStack(spacing: 10) {
            Button {
                changeWeek(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline.weight(.semibold))
                    .frame(width: 34, height: 34)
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
                .frame(maxWidth: .infinity)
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
                        .frame(minWidth: 44, minHeight: 34)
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
                    .frame(width: 34, height: 34)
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
        .gesture(weekSwipeGesture)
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

    private func updateHorizontalStretchPreview(scale: CGFloat, location: CGPoint, contentSize: CGSize) {
        horizontalStretchAnchor = stretchAnchor(for: location, contentSize: contentSize)
        activeHorizontalStretch = clampedHorizontalStretch(committedHorizontalStretch * scale) / committedHorizontalStretch
    }

    private func commitHorizontalStretch(scale: CGFloat, location: CGPoint, contentSize: CGSize) {
        horizontalStretchAnchor = stretchAnchor(for: location, contentSize: contentSize)
        committedHorizontalStretch = clampedHorizontalStretch(committedHorizontalStretch * scale)
        activeHorizontalStretch = 1
    }

    private func stretchAnchor(for location: CGPoint, contentSize: CGSize) -> UnitPoint {
        guard contentSize.width > 0, contentSize.height > 0 else { return .topLeading }
        return UnitPoint(
            x: min(max(location.x / contentSize.width, 0), 1),
            y: min(max(location.y / contentSize.height, 0), 1)
        )
    }

    private func resetHorizontalStretch() {
        committedHorizontalStretch = 1
        activeHorizontalStretch = 1
        horizontalStretchAnchor = .topLeading
    }

    private var weekRangeText: String {
        guard let firstDay = weekDays.first, let lastDay = weekDays.last else { return "" }
        return text.weekRange(firstDay, lastDay)
    }

    private func weekRangeText(containing date: Date) -> String {
        let interval = CourseSchedule.weekInterval(containing: date, calendar: calendar)
        guard let lastDay = calendar.date(byAdding: .day, value: 6, to: interval.start) else {
            return text.shortDate(interval.start)
        }
        return text.weekRange(interval.start, lastDay)
    }

    private func grid(dayWidth: CGFloat, scheduleWidth: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color(.systemBackground)

            ForEach(Array(weekDays.enumerated()), id: \.offset) { index, day in
                dayColumnCalendarMark(for: day, dayWidth: dayWidth)
                    .offset(x: timeColumnWidth + CGFloat(index) * dayWidth)
            }

            ForEach(Array(weekDays.enumerated()), id: \.offset) { index, day in
                dayHeader(day)
                    .frame(width: dayWidth, height: headerHeight)
                    .offset(x: timeColumnWidth + CGFloat(index) * dayWidth)
            }

            ForEach(hourMarks, id: \.self) { hour in
                let index = hour - visibleStartHour

                Text(String(format: "%02d:00", hour % 24))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: timeColumnWidth - 8, alignment: .trailing)
                    .offset(x: 0, y: headerHeight + CGFloat(index) * hourHeight - 8)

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

    private func scrollAnchors(scheduleWidth: CGFloat, dayWidth: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .id(contentTopAnchorID)

            Color.clear
                .frame(width: 1, height: 1)
                .offset(y: headerHeight + CGFloat(defaultStartHour - visibleStartHour) * hourHeight)
                .id(defaultStartHourAnchorID)

            Color.clear
                .frame(width: 1, height: 1)
                .offset(x: todayAnchorX(dayWidth: dayWidth), y: headerHeight)
                .id(todayAnchorID)

            Color.clear
                .frame(width: 1, height: 1)
                .offset(
                    x: todayAnchorX(dayWidth: dayWidth),
                    y: headerHeight + currentTimeOffsetY
                )
                .id(currentTimeAnchorID)
        }
    }

    private func resetInitialScrollPosition(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            let anchorID: String
            switch appSettings.initialScrollTarget {
            case .defaultStart:
                anchorID = visibleStartHour < defaultStartHour ? defaultStartHourAnchorID : contentTopAnchorID
            case .currentTime:
                anchorID = weekOffset == 0 ? currentTimeAnchorID : defaultStartHourAnchorID
            case .today:
                anchorID = weekOffset == 0 ? todayAnchorID : defaultStartHourAnchorID
            }
            proxy.scrollTo(anchorID, anchor: .top)
        }
    }

    private func todayAnchorX(dayWidth: CGFloat) -> CGFloat {
        guard let todayColumn = columnIndex(for: Date()) else { return 0 }
        return timeColumnWidth + CGFloat(todayColumn) * dayWidth
    }

    private var currentTimeOffsetY: CGFloat {
        let minutes = dayRelativeMinutes(for: Date(), on: Date())
        let clampedMinutes = min(max(minutes, visibleStartHour * 60), visibleEndHour * 60)
        return CGFloat(clampedMinutes - visibleStartHour * 60) / 60 * hourHeight
    }

    private var weekSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 28, coordinateSpace: .local)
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
        ForEach(blockLayouts(dayWidth: dayWidth)) { layout in
            let instance = layout.instance

            Button {
                select(instance)
            } label: {
                CourseBlock(instance: instance, blockHeight: layout.height)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text.editCourseAccessibility(instance.course.name))
            .contextMenu {
                scheduleBlockContextMenu(for: instance)
            }
            .frame(width: layout.width, height: layout.height)
            .offset(x: layout.x, y: layout.y)
        }
    }

    private func blockLayouts(dayWidth: CGFloat) -> [ScheduleBlockLayout] {
        var layouts: [ScheduleBlockLayout] = []

        for column in weekDays.indices {
            let columnInstances = instances
                .filter { instance in
                    columnIndex(for: instance.startDate) == column && isInsideDisplayedHours(instance)
                }
                .sorted {
                    if $0.startDate == $1.startDate {
                        return $0.endDate < $1.endDate
                    }
                    return $0.startDate < $1.startDate
                }

            var group: [ScheduledCourseInstance] = []
            var groupEnd = Date.distantPast

            for instance in columnInstances {
                if group.isEmpty || instance.startDate < groupEnd {
                    group.append(instance)
                    groupEnd = max(groupEnd, instance.endDate)
                } else {
                    layouts.append(contentsOf: layoutsForOverlapGroup(group, column: column, dayWidth: dayWidth))
                    group = [instance]
                    groupEnd = instance.endDate
                }
            }

            if !group.isEmpty {
                layouts.append(contentsOf: layoutsForOverlapGroup(group, column: column, dayWidth: dayWidth))
            }
        }

        return layouts
    }

    private func layoutsForOverlapGroup(_ group: [ScheduledCourseInstance], column: Int, dayWidth: CGFloat) -> [ScheduleBlockLayout] {
        let horizontalSpacing: CGFloat = group.count > 1 ? 3 : 0
        var laneEndDates: [Date] = []
        var assignments: [(instance: ScheduledCourseInstance, lane: Int)] = []

        for instance in group.sorted(by: { $0.startDate < $1.startDate }) {
            if let lane = laneEndDates.firstIndex(where: { $0 <= instance.startDate }) {
                laneEndDates[lane] = instance.endDate
                assignments.append((instance, lane))
            } else {
                laneEndDates.append(instance.endDate)
                assignments.append((instance, laneEndDates.count - 1))
            }
        }

        let laneCount = max(1, laneEndDates.count)
        let availableWidth = dayWidth - 8 - horizontalSpacing * CGFloat(laneCount - 1)
        let laneWidth = max(26, availableWidth / CGFloat(laneCount))
        let baseX = timeColumnWidth + CGFloat(column) * dayWidth + 4

        return assignments.map { assignment in
            let height = blockHeight(for: assignment.instance)
            return ScheduleBlockLayout(
                instance: assignment.instance,
                x: baseX + CGFloat(assignment.lane) * (laneWidth + horizontalSpacing),
                y: headerHeight + yOffset(for: assignment.instance, blockHeight: height),
                width: laneWidth,
                height: height
            )
        }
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
            if !indicators.isEmpty {
                dayHeaderIndicatorDots(indicators)
            }
        }
        .padding(.top, 4)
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
        let day = calendar.startOfDay(for: date)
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
        let weekdayValue = calendar.component(.weekday, from: date)
        return displayedWeekdays.firstIndex { $0.rawValue == weekdayValue }
    }

    private func yOffset(for instance: ScheduledCourseInstance, blockHeight: CGFloat) -> CGFloat {
        let startMinutes = max(startMinuteInDisplayDay(for: instance), visibleStartHour * 60)
        let rawOffset = CGFloat(startMinutes - visibleStartHour * 60) / 60 * hourHeight + 2
        let maxOffset = hourHeight * CGFloat(visibleEndHour - visibleStartHour) - blockHeight
        return min(max(rawOffset, 2), max(2, maxOffset))
    }

    private func blockHeight(for instance: ScheduledCourseInstance) -> CGFloat {
        let visibleStart = max(startMinuteInDisplayDay(for: instance), visibleStartHour * 60)
        let visibleEnd = min(endMinuteInDisplayDay(for: instance), visibleEndHour * 60)
        return max(44, CGFloat(visibleEnd - visibleStart) / 60 * hourHeight - 4)
    }

    private func isInsideDisplayedHours(_ instance: ScheduledCourseInstance) -> Bool {
        let visibleStart = visibleStartHour * 60
        let visibleEnd = visibleEndHour * 60
        return endMinuteInDisplayDay(for: instance) > visibleStart
            && startMinuteInDisplayDay(for: instance) < visibleEnd
    }

    private func startMinuteInDisplayDay(for instance: ScheduledCourseInstance) -> Int {
        dayRelativeMinutes(for: instance.startDate, on: instance.startDate)
    }

    private func endMinuteInDisplayDay(for instance: ScheduledCourseInstance) -> Int {
        max(startMinuteInDisplayDay(for: instance) + 1, dayRelativeMinutes(for: instance.endDate, on: instance.startDate))
    }

    private func dayRelativeMinutes(for date: Date, on displayDay: Date) -> Int {
        let dayStart = calendar.startOfDay(for: displayDay)
        return Int(date.timeIntervalSince(dayStart) / 60)
    }

    private func select(_ instance: ScheduledCourseInstance) {
        if case .event(let event, _) = instance.source {
            onEventSelected(event.id)
        } else {
            onCourseSelected(instance.course.id)
        }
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
                store.setEventCompleted(event, isCompleted: true)
            } label: {
                Label(text.markEventCompletedAction, systemImage: "checkmark.circle")
            }

            Button(role: .destructive) {
                store.deleteEvent(event)
            } label: {
                Label(text.deleteEventLabel, systemImage: "trash")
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

private struct ScheduleBlockLayout: Identifiable {
    let instance: ScheduledCourseInstance
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat

    var id: String {
        instance.id
    }
}

private struct PinchGestureOverlay: UIViewRepresentable {
    let onChanged: (CGFloat, CGPoint) -> Void
    let onEnded: (CGFloat, CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChanged: onChanged, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let recognizer = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGFloat, CGPoint) -> Void
        var onEnded: (CGFloat, CGPoint) -> Void
        private var lastReportedScale: CGFloat = 1
        private var lastReportedLocation: CGPoint = .zero

        init(onChanged: @escaping (CGFloat, CGPoint) -> Void, onEnded: @escaping (CGFloat, CGPoint) -> Void) {
            self.onChanged = onChanged
            self.onEnded = onEnded
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let location = recognizer.location(in: view)

            switch recognizer.state {
            case .began:
                lastReportedScale = recognizer.scale
                lastReportedLocation = location
                onChanged(recognizer.scale, location)
            case .changed:
                let scaleDelta = abs(recognizer.scale - lastReportedScale)
                let locationDelta = hypot(location.x - lastReportedLocation.x, location.y - lastReportedLocation.y)
                guard scaleDelta >= 0.012 || locationDelta >= 8 else { return }
                lastReportedScale = recognizer.scale
                lastReportedLocation = location
                onChanged(recognizer.scale, location)
            case .ended, .cancelled, .failed:
                onEnded(recognizer.scale, location)
                lastReportedScale = 1
                lastReportedLocation = .zero
                recognizer.scale = 1
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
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
                    accentColor.opacity(isEvent ? 0.88 : 0.68),
                    style: StrokeStyle(lineWidth: isEvent ? 1.4 : 1, dash: isEvent ? [4, 3] : [])
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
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
}

extension Color {
    static func accessibleCourseColor(for id: UUID) -> Color {
        let palette = [
            "#0072B2", "#D55E00", "#009E73", "#CC79A7",
            "#E69F00", "#56B4E9", "#F0E442", "#000000"
        ]
        let index = abs(id.uuidString.hashValue) % palette.count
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
