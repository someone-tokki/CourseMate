import SharedCourseKit
import SwiftUI
import WidgetKit

struct NextCourseEntry: TimelineEntry {
    let date: Date
    let nextCourse: ScheduledCourseInstance?
    var unavailable = false
    /// What the Lock Screen ring counts down. Other styles do not use it.
    var countdown: DateInterval?

    static var sample: NextCourseEntry {
        let preview = SampleCourseData.preview(language: .load())
        return NextCourseEntry(date: preview.date, nextCourse: preview.item)
    }
}

struct NextCourseProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextCourseEntry {
        .sample
    }

    func getSnapshot(in context: Context, completion: @escaping (NextCourseEntry) -> Void) {
        // The gallery should show what the widget looks like, even during a holiday.
        guard !context.isPreview else {
            completion(.sample)
            return
        }
        guard let catalog = try? CourseStorage.readCatalog() else {
            completion(NextCourseEntry(date: Date(), nextCourse: nil, unavailable: true))
            return
        }
        if context.family == .accessoryCircular, let entry = ringTimeline(catalog).entries.first {
            completion(entry)
            return
        }
        completion(NextCourseEntry(date: Date(), nextCourse: WidgetSettings.nextItem(catalog: catalog, family: context.family)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextCourseEntry>) -> Void) {
        guard let catalog = try? CourseStorage.readCatalog() else {
            let entry = NextCourseEntry(date: Date(), nextCourse: nil, unavailable: true)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
            return
        }
        if context.family == .accessoryCircular {
            completion(ringTimeline(catalog))
            return
        }
        let settings = WidgetSettings.current
        let plan = CourseSchedule.widgetTimeline(
            from: Date(), catalog: catalog, surface: .widget, policy: settings.displayPolicy,
            includeCourses: settings.includesCourses(in: context.family),
            includeEvents: settings.includesEvents(in: context.family),
            countdownLead: context.family.isLockScreen ? LockScreenView.countdownLead : nil
        )
        let entries = plan.changes.map { NextCourseEntry(date: $0.date, nextCourse: $0.item) }
        completion(Timeline(entries: entries, policy: .after(plan.refresh)))
    }

    private func ringTimeline(_ catalog: CourseCatalog) -> Timeline<NextCourseEntry> {
        let settings = WidgetSettings.current
        let plan = CourseSchedule.countdownTimeline(
            from: Date(), catalog: catalog, surface: .widget,
            includeCourses: settings.includesCourses(in: .accessoryCircular),
            includeEvents: settings.includesEvents(in: .accessoryCircular),
            firstLead: LockScreenView.countdownLead
        )
        let entries = plan.changes.map { NextCourseEntry(date: $0.date, nextCourse: $0.item, countdown: $0.span) }
        return Timeline(entries: entries, policy: .after(plan.refresh))
    }
}

struct NextCourseWidget: Widget {
    let kind = "NextCourseWidget"
    private let language = AppLanguage.load()

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NextCourseProvider()) { entry in
            NextCourseWidgetView(entry: entry)
        }
        .configurationDisplayName(language.localized("下一事件", "Up Next"))
        .description(language.localized("显示下一节课或下一事件的名称、时间和地点。", "See the name, time and location of your next class or event."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct NextCourseWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextCourseEntry
    private let settings = WidgetSettings.current
    private let language = AppLanguage.load()

    var body: some View {
        Group {
            if family.isLockScreen {
                LockScreenView(entry: entry, settings: settings, language: language)
            } else if entry.unavailable {
                Label(language.localized("请打开 CourseMate 检查课表", "Open CourseMate to check your schedule"), systemImage: "calendar.badge.exclamationmark")
            } else if let nextCourse = entry.nextCourse {
                switch family {
                case .systemMedium:
                    mediumView(nextCourse)
                default:
                    smallView(nextCourse)
                }
            } else {
                emptyView(settings: settings)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func smallView(_ nextCourse: ScheduledCourseInstance) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title(for: nextCourse, compact: true))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if let badge = badge(for: nextCourse) {
                Text(badge)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color(hex: nextCourse.course.colorHex))
            }

            Text(nextCourse.course.name)
                .font(.headline.weight(.bold))
                .lineLimit(2)
                .minimumScaleFactor(0.78)

            Spacer(minLength: 0)

            Label(nextCourse.startDate.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                .font(.caption.weight(.semibold))
                .lineLimit(1)

            if let location = displayLocation(for: nextCourse), settings.showsLocation {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.top)
        .padding(.bottom)
        .padding(.leading, 8)
        .padding(.trailing, 4)
    }

    private func mediumView(_ nextCourse: ScheduledCourseInstance) -> some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(hex: nextCourse.course.colorHex))
                .frame(width: 6)

            VStack(alignment: .leading, spacing: 8) {
                Text(title(for: nextCourse, compact: false))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if let badge = badge(for: nextCourse) {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color(hex: nextCourse.course.colorHex))
                }

                Text(nextCourse.course.name)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                HStack(spacing: 12) {
                    Label(timeRange(for: nextCourse), systemImage: "clock")
                    if let location = displayLocation(for: nextCourse), settings.showsLocation {
                        Label(location, systemImage: "mappin.and.ellipse")
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if settings.showsInstructor, !nextCourse.course.instructor.isEmpty {
                    Text(nextCourse.course.instructor)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding()
    }

    private func emptyView(settings: WidgetSettings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "calendar")
                .font(.title2)
            Text(settings.displayPolicy.onlyShowsToday
                 ? language.localized("今日无剩余日程", "Nothing else today")
                 : language.localized("没有即将开始的事件", "Nothing coming up"))
                .font(.headline)
                .lineLimit(2)
            if !settings.displayPolicy.onlyShowsToday {
                Text(language.localized("去 App 里添加课程或事件", "Add a class or event in the app"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding()
    }

    private func timeRange(for nextCourse: ScheduledCourseInstance) -> String {
        if CourseSchedule.isPointEvent(nextCourse) { return nextCourse.startDate.formatted(date: .omitted, time: .shortened) }
        return "\(nextCourse.startDate.formatted(date: .omitted, time: .shortened))-\(nextCourse.endDate.formatted(date: .omitted, time: .shortened))"
    }

    private func displayLocation(for nextCourse: ScheduledCourseInstance) -> String? {
        let location = nextCourse.course.location.trimmingCharacters(in: .whitespacesAndNewlines)
        return location.isEmpty ? nil : location
    }

    private func title(for nextCourse: ScheduledCourseInstance, compact: Bool) -> String {
        if case .event = nextCourse.source {
            return language.localized("下一事件", "Next Event")
        }
        return language.localized(compact ? "下一节" : "下一节课", "Next Class")
    }

    private func badge(for nextCourse: ScheduledCourseInstance) -> String? {
        switch nextCourse.source {
        case .replacement:
            return language.localized("额外加课", "Extra Class")
        case .event(_, let category):
            return category.name
        case .recurring:
            return nil
        }
    }
}

private extension WidgetFamily {
    var isLockScreen: Bool {
        switch self {
        case .accessoryRectangular, .accessoryCircular, .accessoryInline: true
        default: false
        }
    }
}

/// The Lock Screen drops course colors, so weight, symbols and gray levels carry the hierarchy.
private struct LockScreenView: View {
    nonisolated static let countdownLead: TimeInterval = 60 * 60

    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.isLuminanceReduced) private var isDimmed
    let entry: NextCourseEntry
    let settings: WidgetSettings
    let language: AppLanguage

    var body: some View {
        Group {
            if let item = entry.nextCourse {
                switch family {
                case .accessoryInline: inline(item)
                case .accessoryCircular: circular(item)
                default: rectangular(item)
                }
            } else {
                message
            }
        }
        .widgetURL(URL(string: "coursemate://schedule"))
    }

    private func rectangular(_ item: ScheduledCourseInstance) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            styled(timeStyle, boxWidth: 92) { status(item) }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            styled(nameStyle, boxWidth: 116) { Text(name(item)) }
                .font(.headline)
                .widgetAccentable()
                .privacySensitive(!hidesDetails)
            if !hidesDetails, let detail = detail(item) {
                styled(locationStyle, boxWidth: 72) { detail }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .privacySensitive()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private static let inlineBox: UIImage = {
        let size = CGSize(width: 48, height: 12)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.gray.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3).fill()
        }
    }()

    /// Boxes have a fixed width, so they do not hint at the length of what they cover.
    @ViewBuilder private func styled<Content: View>(
        _ style: AlwaysOnStyle, boxWidth: CGFloat, @ViewBuilder content: () -> Content
    ) -> some View {
        switch style {
        case .show: content()
        case .grayBox:
            Text(verbatim: " ")
                .frame(width: boxWidth)
                .overlay {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.gray)
                        .padding(.vertical, 2)
                }
                .accessibilityHidden(true)
        case .hide: EmptyView()
        }
    }

    private var timeStyle: AlwaysOnStyle { isDimmed ? settings.alwaysOnTime : .show }
    private var nameStyle: AlwaysOnStyle { isDimmed ? settings.alwaysOnName : .show }
    private var locationStyle: AlwaysOnStyle { isDimmed ? settings.alwaysOnLocation : .show }

    private func circular(_ item: ScheduledCourseInstance) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            ring(item)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name(item))
        .accessibilityValue(circularTime(item))
    }

    @ViewBuilder private func ring(_ item: ScheduledCourseInstance) -> some View {
        // The ring gives the time away, so it stays full when the time is covered.
        if let span = entry.countdown, timeStyle == .show {
            ProgressView(timerInterval: span.start...span.end, countsDown: true) { EmptyView() } currentValueLabel: {
                circularLabel(item)
            }
            .progressViewStyle(.circular)
        } else {
            ProgressView(value: 1) { EmptyView() } currentValueLabel: { circularLabel(item) }
                .progressViewStyle(.circular)
        }
    }

    private func circularLabel(_ item: ScheduledCourseInstance) -> some View {
        VStack(spacing: 0) {
            Image(systemName: icon(item))
                .font(timeStyle == .hide ? .title3 : .caption2)
            styled(timeStyle, boxWidth: 32) { Text(circularTime(item)) }
                .font(.system(size: 13, weight: .semibold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
    }

    private func inline(_ item: ScheduledCourseInstance) -> some View {
        // This family draws a single line of text and drops other views, so its boxes are images inside the text.
        func part(_ text: String, _ style: AlwaysOnStyle) -> Text? {
            switch style {
            case .show: Text(text)
            case .grayBox: Text(Image(uiImage: Self.inlineBox))
            case .hide: nil
            }
        }
        let started = phase(item) == .started
        let when = part(started ? startedText(item) : dayPrefix(item) + time(item.startDate), timeStyle)
        let name = part(name(item), nameStyle)
        let title = (started ? [name, when] : [when, name]).compactMap { $0 }
        return Label {
            if title.count == 2 { Text("\(title[0]) \(title[1])") } else { title.first ?? Text(verbatim: "") }
        } icon: {
            Image(systemName: icon(item))
        }
        .privacySensitive(!hidesDetails)
    }

    /// A neutral word reads better than the system's gray bars and keeps the time visible.
    private var hidesDetails: Bool {
        settings.lockScreenDetail == .timeOnly || redactionReasons.contains(.privacy)
    }

    private func name(_ item: ScheduledCourseInstance) -> String {
        guard hidesDetails else { return item.course.name }
        if case .event = item.source { return language.localized("事件", "Event") }
        return language.localized("课程", "Class")
    }

    private var message: some View {
        let text = entry.unavailable
            ? language.localized("请打开 CourseMate 检查课表", "Open CourseMate to check your schedule")
            : settings.displayPolicy.onlyShowsToday || family == .accessoryCircular
                ? language.localized("今日无剩余日程", "Nothing else today")
                : language.localized("没有即将开始的事件", "Nothing coming up")
        let symbol = entry.unavailable ? "calendar.badge.exclamationmark" : "calendar"
        return Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: symbol).font(.title2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text)
            } else {
                Label(text, systemImage: symbol)
                    .font(.headline)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func phase(_ item: ScheduledCourseInstance) -> CourseSchedule.DisplayPhase {
        CourseSchedule.displayPhase(of: item, at: entry.date, countdownLead: Self.countdownLead)
    }

    @ViewBuilder private func status(_ item: ScheduledCourseInstance) -> some View {
        switch phase(item) {
        case .upcoming:
            Text(dayPrefix(item) + timeRange(item))
        case .soon:
            HStack(spacing: 0) {
                Text(time(item.startDate) + " · ")
                countdown(to: item.startDate)
            }
        case .started where CourseSchedule.isPointEvent(item):
            Text("\(time(item.startDate)) · \(startedText(item))")
        case .started:
            Text(language.localized("进行中 · \(time(item.endDate)) 结束", "Now · ends \(time(item.endDate))"))
        }
    }

    /// The system keeps this text current, so it needs no timeline entries of its own.
    @ViewBuilder private func countdown(to start: Date) -> some View {
        if #available(iOS 18.0, *) {
            // The style rounds down. Aim just past the start so the last minute reads 1, not 0.
            let end = start.addingTimeInterval(59)
            let remaining = Text(.currentDate, format: .offset(to: end, allowedFields: [.minute], maxFieldCount: 1, sign: .never))
            Group {
                switch language {
                case .simplifiedChinese: Text("还有 \(remaining)")
                case .english: Text("in \(remaining)")
                }
            }
            .environment(\.locale, language.locale)
        } else {
            Text(timerInterval: start.addingTimeInterval(-Self.countdownLead)...start, countsDown: true)
                .monospacedDigit()
        }
    }

    private func startedText(_ item: ScheduledCourseInstance) -> String {
        CourseSchedule.isPointEvent(item)
            ? language.localized("已到时间", "Due now")
            : language.localized("进行中", "Now")
    }

    private func detail(_ item: ScheduledCourseInstance) -> Text? {
        var kind: String?
        switch item.source {
        case .recurring: break
        case _ where nameStyle != .show: break
        case .replacement: kind = language.localized("额外加课", "Extra Class")
        case .event(_, let category): kind = category.name
        }
        let location = item.course.location.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = settings.lockScreenDetail == .nameAndLocation && !location.isEmpty ? location : nil
        switch (kind, place) {
        case (let kind?, let place?): return Text("\(kind) · \(place)")
        case (let kind?, nil): return Text(kind)
        case (nil, let place?): return Text("\(Image(systemName: "mappin")) \(place)")
        case (nil, nil): return nil
        }
    }

    private func icon(_ item: ScheduledCourseInstance) -> String {
        if case .event(_, let category) = item.source { return category.symbolName }
        return "book"
    }

    private func circularTime(_ item: ScheduledCourseInstance) -> String {
        let ongoing = phase(item) == .started && !CourseSchedule.isPointEvent(item)
        let date = ongoing ? item.endDate : item.startDate
        guard language == .english else { return time(date) }
        // There is no room for AM or PM inside the ring.
        return date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits)",
            timeZone: .autoupdatingCurrent, calendar: .autoupdatingCurrent
        ))
    }

    /// An absolute day stays right even if the system delays the midnight refresh.
    private func dayPrefix(_ item: ScheduledCourseInstance) -> String {
        let calendar = Calendar.autoupdatingCurrent
        guard !calendar.isDate(item.startDate, inSameDayAs: entry.date) else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: entry.date), to: item.startDate).day ?? 0
        let style = Date.FormatStyle(locale: language.locale)
        return item.startDate.formatted(days < 7 ? style.weekday(.abbreviated) : style.month(.defaultDigits).day()) + " "
    }

    /// The extension's own locale does not follow the app's language setting.
    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(language.locale))
    }

    private func timeRange(_ item: ScheduledCourseInstance) -> String {
        guard !CourseSchedule.isPointEvent(item) else { return time(item.startDate) }
        return "\(time(item.startDate))–\(time(item.endDate))"
    }
}

private struct WidgetSettings {
    enum DisplayTarget: String {
        case nextCourse
        case nextEvent
    }

    static let displayTargetKey = "settings.widget.displayTarget"
    static let showsNextCourseKey = "settings.widget.showsNextCourse"
    static let showsNextEventKey = "settings.widget.showsNextEvent"
    static let showsLocationKey = "settings.widget.showsLocation"
    static let showsInstructorKey = "settings.widget.showsInstructor"
    static let globallyShowsEventsInWidgetKey = "settings.events.globalWidget"

    var showsNextCourse: Bool
    var showsNextEvent: Bool
    var showsLocation: Bool
    var showsInstructor: Bool
    var globallyShowsEventsInWidget: Bool
    var lockScreenDetail: LockScreenDetail
    var lockScreenShowsEvents: Bool
    var alwaysOnTime: AlwaysOnStyle
    var alwaysOnName: AlwaysOnStyle
    var alwaysOnLocation: AlwaysOnStyle
    var displayPolicy: NextItemDisplayPolicy

    static var current: WidgetSettings {
        let defaults = UserDefaults(suiteName: CourseStorage.defaultAppGroupIdentifier) ?? .standard
        let legacyDisplayTarget = defaults.string(forKey: displayTargetKey).flatMap(DisplayTarget.init(rawValue:)) ?? .nextCourse
        return WidgetSettings(
            showsNextCourse: defaults.object(forKey: showsNextCourseKey) as? Bool ?? (legacyDisplayTarget == .nextCourse),
            showsNextEvent: defaults.object(forKey: showsNextEventKey) as? Bool ?? (legacyDisplayTarget == .nextEvent),
            showsLocation: defaults.object(forKey: showsLocationKey) as? Bool ?? true,
            showsInstructor: defaults.object(forKey: showsInstructorKey) as? Bool ?? true,
            globallyShowsEventsInWidget: defaults.object(forKey: globallyShowsEventsInWidgetKey) as? Bool ?? true,
            lockScreenDetail: .load(),
            lockScreenShowsEvents: defaults.object(forKey: LockScreenDetail.showsEventsKey) as? Bool ?? LockScreenDetail.defaultShowsEvents,
            alwaysOnTime: .load(AlwaysOnStyle.timeKey),
            alwaysOnName: .load(AlwaysOnStyle.nameKey),
            alwaysOnLocation: .load(AlwaysOnStyle.locationKey),
            displayPolicy: NextItemDisplayPolicy.load()
        )
    }

    // The Lock Screen always shows classes and has its own switch for events.
    func includesCourses(in family: WidgetFamily) -> Bool {
        family.isLockScreen || showsNextCourse
    }

    func includesEvents(in family: WidgetFamily) -> Bool {
        globallyShowsEventsInWidget && (family.isLockScreen ? lockScreenShowsEvents : showsNextEvent)
    }

    static func nextItem(after date: Date = Date(), catalog: CourseCatalog, family: WidgetFamily) -> ScheduledCourseInstance? {
        let settings = current
        return CourseSchedule.nextCourse(
            after: date, catalog: catalog, eventVisibilitySurface: .widget,
            displayPolicy: settings.displayPolicy,
            includeCourses: settings.includesCourses(in: family),
            includeEvents: settings.includesEvents(in: family)
        )
    }
}

private extension Color {
    init(hex: String) {
        let trimmed = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var integer: UInt64 = 0
        Scanner(string: trimmed).scanHexInt64(&integer)

        let red = Double((integer & 0xFF0000) >> 16) / 255
        let green = Double((integer & 0x00FF00) >> 8) / 255
        let blue = Double(integer & 0x0000FF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}
