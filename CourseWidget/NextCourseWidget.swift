import SharedCourseKit
import SwiftUI
import WidgetKit

struct NextCourseEntry: TimelineEntry {
    let date: Date
    let nextCourse: ScheduledCourseInstance?
}

struct NextCourseProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextCourseEntry {
        NextCourseEntry(date: Date(), nextCourse: WidgetSettings.nextItem(catalog: SampleCourseData.catalog))
    }

    func getSnapshot(in context: Context, completion: @escaping (NextCourseEntry) -> Void) {
        let catalog = CourseStorage.loadCatalog()
        completion(NextCourseEntry(date: Date(), nextCourse: WidgetSettings.nextItem(catalog: catalog)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextCourseEntry>) -> Void) {
        let catalog = CourseStorage.loadCatalog()
        let now = Date()
        let nextCourse = WidgetSettings.nextItem(after: now, catalog: catalog)
        let entry = NextCourseEntry(date: now, nextCourse: nextCourse)
        let settings = WidgetSettings.current

        let refreshDate = nextCourse.map { course in
            let relevantDate = CourseSchedule.displayDeadline(for: course, policy: settings.displayPolicy)
            return relevantDate.addingTimeInterval(60)
        } ?? Self.emptyRefreshDate(after: now, displayPolicy: settings.displayPolicy)

        completion(Timeline(entries: [entry], policy: .after(refreshDate)))
    }

    private static func emptyRefreshDate(after date: Date, displayPolicy: NextItemDisplayPolicy) -> Date {
        let calendar = Calendar.autoupdatingCurrent
        if displayPolicy.onlyShowsToday,
           let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) {
            return tomorrow.addingTimeInterval(60)
        }

        return calendar.date(byAdding: .hour, value: 1, to: date) ?? date.addingTimeInterval(3600)
    }
}

struct NextCourseWidget: Widget {
    let kind = "NextCourseWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NextCourseProvider()) { entry in
            NextCourseWidgetView(entry: entry)
        }
        .configurationDisplayName("下一事件")
        .description("显示下一节课或下一事件的名称、时间和地点。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct NextCourseWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextCourseEntry
    private let settings = WidgetSettings.current

    var body: some View {
        Group {
            if let nextCourse = entry.nextCourse {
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
            Text(settings.displayPolicy.onlyShowsToday ? "今日无剩余日程" : "没有即将开始的事件")
                .font(.headline)
                .lineLimit(2)
            if !settings.displayPolicy.onlyShowsToday {
                Text("去 App 里添加课程或事件")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding()
    }

    private func timeRange(for nextCourse: ScheduledCourseInstance) -> String {
        "\(nextCourse.startDate.formatted(date: .omitted, time: .shortened))-\(nextCourse.endDate.formatted(date: .omitted, time: .shortened))"
    }

    private func displayLocation(for nextCourse: ScheduledCourseInstance) -> String? {
        let location = nextCourse.course.location.trimmingCharacters(in: .whitespacesAndNewlines)
        return location.isEmpty ? nil : location
    }

    private func title(for nextCourse: ScheduledCourseInstance, compact: Bool) -> String {
        if case .event = nextCourse.source {
            return compact ? "下一事件" : "下一事件"
        }
        return compact ? "下一节" : "下一节课"
    }

    private func badge(for nextCourse: ScheduledCourseInstance) -> String? {
        switch nextCourse.source {
        case .replacement:
            return "额外加课"
        case .event(_, let category):
            return category.name
        case .recurring:
            return nil
        }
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
            displayPolicy: NextItemDisplayPolicy.load()
        )
    }

    static func nextItem(after date: Date = Date(), catalog: CourseCatalog) -> ScheduledCourseInstance? {
        let settings = current
        if !settings.showsNextCourse && (!settings.showsNextEvent || !settings.globallyShowsEventsInWidget) {
            return nil
        }

        let calendar = Calendar.autoupdatingCurrent
        let fallbackSearchEnd = calendar.date(byAdding: .day, value: 21, to: date) ?? date.addingTimeInterval(21 * 24 * 60 * 60)
        let fullSearchEnd = catalog.activeSemester.map { max($0.endsOn, fallbackSearchEnd) } ?? fallbackSearchEnd
        let searchEnd = CourseSchedule.searchEnd(for: date, fullSearchEnd: fullSearchEnd, calendar: calendar, displayPolicy: settings.displayPolicy)
        let interval = DateInterval(start: date, end: searchEnd)

        return CourseSchedule.instances(in: interval, catalog: catalog, calendar: calendar, eventVisibilitySurface: .widget)
            .filter { CourseSchedule.displayDeadline(for: $0, policy: settings.displayPolicy) > date }
            .filter { instance in
                switch instance.source {
                case .event:
                    return settings.showsNextEvent && settings.globallyShowsEventsInWidget
                default:
                    return settings.showsNextCourse
                }
            }
            .min { left, right in
                if left.startDate == right.startDate {
                    return left.course.name < right.course.name
                }
                return left.startDate < right.startDate
            }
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
