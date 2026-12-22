import SharedCourseKit
import SwiftUI
import Combine

@main
struct WatchCourseMateApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var syncController: WatchCourseCatalogSyncController

    init() {
        let controller = WatchCourseCatalogSyncController()
        _syncController = StateObject(wrappedValue: controller)
        controller.start()
    }

    var body: some Scene {
        WindowGroup {
            WatchTodayCoursesView()
                .environmentObject(syncController)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        syncController.refresh()
                    }
                }
        }
    }
}

struct WatchTodayCoursesView: View {
    @EnvironmentObject private var syncController: WatchCourseCatalogSyncController
    @State private var now = Date()
    @State private var didScrollToInitialItem = false

    private let minuteTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    private var language: AppLanguage { syncController.language }

    private var todayItems: [ScheduledCourseInstance] {
        CourseSchedule.coursesToday(on: now, catalog: syncController.catalog, eventVisibilitySurface: .watch)
    }

    private var remainingItemsCount: Int {
        todayItems.filter { $0.endDate > now }.count
    }

    private var focusedItemID: String? {
        todayItems.first { $0.endDate > now }?.id ?? todayItems.last?.id
    }

    private var todayItemIDs: [String] {
        todayItems.map(\.id)
    }

    var body: some View {
        NavigationStack {
            Group {
                if todayItems.isEmpty {
                    ContentUnavailableView(language.localized("今天没有日程", "Nothing today"), systemImage: "calendar")
                } else {
                    todayItemList
                }
            }
            .navigationTitle(language.localized("今日日程", "Today"))
        }
        .onAppear {
            now = Date()
        }
        .onReceive(minuteTimer) { date in
            now = date
        }
    }

    @ViewBuilder
    private var todayItemList: some View {
        ScrollViewReader { proxy in
            todayItemListContent
                .onAppear {
                    scrollToFocusedItemIfNeeded(proxy)
                }
                .onChange(of: todayItemIDs) { _, _ in
                    didScrollToInitialItem = false
                    scrollToFocusedItemIfNeeded(proxy)
                }
        }
    }

    @ViewBuilder
    private var todayItemListContent: some View {
        #if os(watchOS)
        listContent
            .listStyle(.carousel)
        #else
        listContent
            .listStyle(.plain)
        #endif
    }

    private var listContent: some View {
        List {
            Section {
                ForEach(todayItems) { item in
                    WatchEventRow(item: item, referenceDate: now, isFocused: item.id == focusedItemID, language: language)
                        .id(item.id)
                }
            } header: {
                Text(headerTitle)
            }
        }
    }

    private var headerTitle: String {
        if remainingItemsCount == 0 {
            return language.localized("今日已结束 \(todayItems.count) 项", "Finished today · \(todayItems.count)")
        }

        return language.localized("今日 \(todayItems.count) 项 · 剩余 \(remainingItemsCount) 项", "\(todayItems.count) today · \(remainingItemsCount) left")
    }

    private func scrollToFocusedItemIfNeeded(_ proxy: ScrollViewProxy) {
        guard !didScrollToInitialItem, let focusedItemID else { return }
        didScrollToInitialItem = true

        DispatchQueue.main.async {
            withAnimation(.snappy) {
                proxy.scrollTo(focusedItemID, anchor: .center)
            }
        }
    }
}

private struct WatchEventRow: View {
    let item: ScheduledCourseInstance
    let referenceDate: Date
    let isFocused: Bool
    let language: AppLanguage

    private var isInProgress: Bool {
        item.startDate <= referenceDate && referenceDate < item.endDate
    }

    private var isFinished: Bool {
        item.endDate <= referenceDate
    }

    private var categoryName: String? {
        if case .event(_, let category) = item.source {
            return category.name
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(timeRange)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                if let statusText {
                    Text(statusText)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(statusColor)
                }
            }

            Text(item.course.name)
                .font(.headline)
                .lineLimit(2)
                .foregroundStyle(isFinished ? .secondary : .primary)

            if !item.course.location.isEmpty {
                Label(item.course.location, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if !item.course.instructor.isEmpty {
                Label(item.course.instructor, systemImage: "person")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .listRowBackground(rowBackground)
    }

    private var timeRange: String {
        if CourseSchedule.isPointEvent(item) { return item.startDate.formatted(date: .omitted, time: .shortened) }
        return "\(item.startDate.formatted(date: .omitted, time: .shortened))-\(item.endDate.formatted(date: .omitted, time: .shortened))"
    }

    private var statusText: String? {
        if isInProgress {
            return language.localized("进行中", "Now")
        }

        if isFinished {
            return language.localized("已结束", "Ended")
        }

        if isFocused {
            return language.localized("下一项", "Next")
        }

        return categoryName
    }

    private var statusColor: Color {
        if isInProgress {
            return .green
        }

        if isFinished {
            return .secondary
        }

        return Color(hex: item.course.colorHex)
    }

    @ViewBuilder
    private var rowBackground: some View {
        if isFocused && !isFinished {
            Color(hex: item.course.colorHex).opacity(0.22)
        } else {
            Color.clear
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
