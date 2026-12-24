import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @State private var selectedTab: AppTab = .schedule
    @State private var courseToEdit: UUID?
    @State private var eventToEdit: UUID?

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            ScheduleWeekView { courseID in
                courseToEdit = courseID
                selectedTab = .courses
            } onEventSelected: { eventID in
                eventToEdit = eventID
                selectedTab = .events
            }
                .safeAreaInset(edge: .bottom, spacing: 0) { undoBanner }
                .tabItem {
                    Label(text.scheduleTab, systemImage: "calendar")
                }
                .tag(AppTab.schedule)

            CourseManagementView(courseToEdit: $courseToEdit)
                .safeAreaInset(edge: .bottom, spacing: 0) { undoBanner }
                .tabItem {
                    Label(text.coursesTab, systemImage: "list.bullet.rectangle")
                }
                .tag(AppTab.courses)

            EventManagementView(eventToEdit: $eventToEdit)
                .safeAreaInset(edge: .bottom, spacing: 0) { undoBanner }
                .tabItem {
                    Label(text.eventsTab, systemImage: "calendar.badge.clock")
                }
                .tag(AppTab.events)

            SettingsView()
                .safeAreaInset(edge: .bottom, spacing: 0) { undoBanner }
                .tabItem {
                    Label(text.settingsTab, systemImage: "gearshape")
                }
                .tag(AppTab.settings)
        }
        // Lock Screen widgets open the timetable, whichever tab was last in use.
        .onOpenURL { url in
            if url.scheme == "coursemate", url.host() == "schedule" { selectedTab = .schedule }
        }
        .alert(text.localized("确认删除？", "Confirm Deletion"), isPresented: Binding(
            get: { store.pendingDeletion != nil }, set: { if !$0 { store.pendingDeletion = nil } }
        ), presenting: store.pendingDeletion) { deletion in
            switch deletion {
            case .course(let course):
                Button(text.localized("删除课程，保留事件", "Delete Course, Keep Events"), role: .destructive) {
                    store.deleteCourse(course)
                }
                if store.catalog.events.contains(where: { $0.courseID == course.id }) {
                    Button(text.localized("同时删除关联事件", "Also Delete Events"), role: .destructive) {
                        store.deleteCourse(course, includingEvents: true)
                    }
                }
            case .event(let event):
                Button(text.deleteButton, role: .destructive) { store.deleteEvent(event) }
            case .replacement(let item):
                Button(text.deleteButton, role: .destructive) { store.deleteReplacementClass(item) }
            }
            Button(text.cancelButton, role: .cancel) {}
        } message: { deletion in
            switch deletion {
            case .course(let course): Text(course.name + "\n" + store.courseRemovalMessage(course.id, text: text))
            case .event(let event): Text(event.title)
            case .replacement(let item): Text(text.deleteReplacementClassMessage + "\n" + item.startsAt.formatted())
            }
        }
    }

    @ViewBuilder private var undoBanner: some View {
        if store.undoCatalog != nil {
            HStack {
                Label(text.localized("已删除", "Deleted"), systemImage: "trash")
                Spacer()
                Button(text.localized("撤销", "Undo")) { store.undoDeletion() }
                    .frame(minWidth: 44, minHeight: 44)
                Button { store.dismissUndo() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel(text.doneButton)
            }
            .padding(.leading)
            .background(.regularMaterial)
        }
    }
}

private enum AppTab {
    case schedule
    case courses
    case events
    case settings
}
