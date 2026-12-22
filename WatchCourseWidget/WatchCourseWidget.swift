import SharedCourseKit
import SwiftUI
import WidgetKit

struct WatchNextCourseEntry: TimelineEntry {
    let date: Date
    let nextCourse: ScheduledCourseInstance?
    var unavailable = false
}

private enum WatchWidgetSettings {
    static var displayPolicy: NextItemDisplayPolicy {
        NextItemDisplayPolicy.load()
    }
}

struct WatchNextCourseProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchNextCourseEntry {
        WatchNextCourseEntry(
            date: Date(),
            nextCourse: CourseSchedule.nextCourse(
                catalog: SampleCourseData.catalog,
                eventVisibilitySurface: .watch,
                displayPolicy: WatchWidgetSettings.displayPolicy
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchNextCourseEntry) -> Void) {
        guard let catalog = try? CourseStorage.readCatalog() else {
            completion(WatchNextCourseEntry(date: Date(), nextCourse: nil, unavailable: true))
            return
        }
        completion(
            WatchNextCourseEntry(
                date: Date(),
                nextCourse: CourseSchedule.nextCourse(
                    catalog: catalog,
                    eventVisibilitySurface: .watch,
                    displayPolicy: WatchWidgetSettings.displayPolicy
                )
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchNextCourseEntry>) -> Void) {
        guard let catalog = try? CourseStorage.readCatalog() else {
            let entry = WatchNextCourseEntry(date: Date(), nextCourse: nil, unavailable: true)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
            return
        }
        let plan = CourseSchedule.widgetTimeline(from: Date(), catalog: catalog, surface: .watch,
                                                 policy: WatchWidgetSettings.displayPolicy)
        let entries = plan.changes.map { WatchNextCourseEntry(date: $0.date, nextCourse: $0.item) }
        completion(Timeline(entries: entries, policy: .after(plan.refresh)))
    }
}

@main
struct WatchCourseWidget: Widget {
    let kind = "WatchCourseWidget"
    private let language = AppLanguage.load()

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchNextCourseProvider()) { entry in
            WatchNextCourseWidgetView(entry: entry)
        }
        .configurationDisplayName(language.localized("下一节课", "Up Next"))
        .description(language.localized("在 Apple Watch 智能叠放中显示下一门课。", "See your next class or event in the Smart Stack."))
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

private struct WatchNextCourseWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchNextCourseEntry
    private let language = AppLanguage.load()

    var body: some View {
        Group {
            if entry.unavailable {
                Label(language.localized("请打开 CourseMate 检查课表", "Open CourseMate to check your schedule"), systemImage: "calendar.badge.exclamationmark")
            } else if let nextCourse = entry.nextCourse {
                switch family {
                case .accessoryInline:
                    Label(inlineTitle(for: nextCourse), systemImage: icon(for: nextCourse))
                case .accessoryCircular:
                    ProgressView(timerInterval: progressInterval(for: nextCourse), countsDown: false) {
                        Image(systemName: icon(for: nextCourse))
                    } currentValueLabel: {
                        Text(nextCourse.startDate, format: .dateTime.hour().minute())
                    }
                    .progressViewStyle(.circular)
                default:
                    rectangular(nextCourse)
                }
            } else {
                Label(WatchWidgetSettings.displayPolicy.onlyShowsToday
                      ? language.localized("今日无剩余日程", "Nothing else today")
                      : language.localized("没有课程", "Nothing coming up"), systemImage: "calendar")
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func rectangular(_ nextCourse: ScheduledCourseInstance) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let badge = badge(for: nextCourse) {
                Text(badge)
                    .font(.caption2.weight(.bold))
            }
            Text(nextCourse.course.name)
                .font(.headline)
                .lineLimit(1)
            Text(timeRange(for: nextCourse))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let location = displayLocation(for: nextCourse) {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func inlineTitle(for nextCourse: ScheduledCourseInstance) -> String {
        let pieces = [
            "\(nextCoursePrefix(nextCourse))\(nextCourse.course.name)",
            nextCourse.startDate.formatted(date: .omitted, time: .shortened),
            displayLocation(for: nextCourse)
        ].compactMap { $0 }

        return pieces.joined(separator: " · ")
    }

    private func nextCoursePrefix(_ nextCourse: ScheduledCourseInstance) -> String {
        switch nextCourse.source {
        case .replacement:
            return language.localized("额外 ", "Extra ")
        case .event:
            return language.localized("事件 ", "Event ")
        case .recurring:
            return ""
        }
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

    private func icon(for nextCourse: ScheduledCourseInstance) -> String {
        if case .event(_, let category) = nextCourse.source {
            return category.symbolName
        }
        return "book"
    }

    private func timeRange(for nextCourse: ScheduledCourseInstance) -> String {
        if CourseSchedule.isPointEvent(nextCourse) { return nextCourse.startDate.formatted(date: .omitted, time: .shortened) }
        return "\(nextCourse.startDate.formatted(date: .omitted, time: .shortened))-\(nextCourse.endDate.formatted(date: .omitted, time: .shortened))"
    }

    private func displayLocation(for nextCourse: ScheduledCourseInstance) -> String? {
        let location = nextCourse.course.location.trimmingCharacters(in: .whitespacesAndNewlines)
        return location.isEmpty ? nil : location
    }

    private func progressInterval(for item: ScheduledCourseInstance) -> ClosedRange<Date> {
        if entry.date < item.startDate {
            return item.startDate.addingTimeInterval(-24 * 60 * 60)...item.startDate
        }
        return item.startDate...item.endDate
    }
}
