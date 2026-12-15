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
        let now = Date()
        let displayPolicy = WatchWidgetSettings.displayPolicy
        let nextCourse = CourseSchedule.nextCourse(after: now, catalog: catalog, eventVisibilitySurface: .watch, displayPolicy: displayPolicy)
        let entry = WatchNextCourseEntry(date: now, nextCourse: nextCourse)

        let refreshDate = nextCourse.map { course in
            let relevantDate = CourseSchedule.displayDeadline(for: course, policy: displayPolicy)
            return relevantDate.addingTimeInterval(60)
        } ?? Self.emptyRefreshDate(after: now, displayPolicy: displayPolicy)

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

@main
struct WatchCourseWidget: Widget {
    let kind = "WatchCourseWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchNextCourseProvider()) { entry in
            WatchNextCourseWidgetView(entry: entry)
        }
        .configurationDisplayName("下一节课")
        .description("在 Apple Watch 智能叠放中显示下一门课。")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

private struct WatchNextCourseWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchNextCourseEntry

    var body: some View {
        Group {
            if entry.unavailable {
                Label("请打开 CourseMate 检查课表", systemImage: "calendar.badge.exclamationmark")
            } else if let nextCourse = entry.nextCourse {
                switch family {
                case .accessoryInline:
                    Label(inlineTitle(for: nextCourse), systemImage: icon(for: nextCourse))
                case .accessoryCircular:
                    Gauge(value: progress(to: nextCourse)) {
                        Image(systemName: icon(for: nextCourse))
                    } currentValueLabel: {
                        Text(nextCourse.startDate, format: .dateTime.hour().minute())
                    }
                    .gaugeStyle(.accessoryCircular)
                default:
                    rectangular(nextCourse)
                }
            } else {
                Label(WatchWidgetSettings.displayPolicy.onlyShowsToday ? "今日无剩余日程" : "没有课程", systemImage: "calendar")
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
            return "额外 "
        case .event:
            return "事件 "
        case .recurring:
            return ""
        }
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

    private func progress(to nextCourse: ScheduledCourseInstance) -> Double {
        let now = Date()
        if now < nextCourse.startDate {
            let oneDayBefore = nextCourse.startDate.addingTimeInterval(-24 * 60 * 60)
            let total = nextCourse.startDate.timeIntervalSince(oneDayBefore)
            return max(0, min(1, now.timeIntervalSince(oneDayBefore) / total))
        }

        let total = nextCourse.endDate.timeIntervalSince(nextCourse.startDate)
        return max(0, min(1, now.timeIntervalSince(nextCourse.startDate) / total))
    }
}
