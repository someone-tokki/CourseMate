import SwiftUI

struct RootView: View {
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
                .tabItem {
                    Label(text.scheduleTab, systemImage: "calendar")
                }
                .tag(AppTab.schedule)

            CourseManagementView(courseToEdit: $courseToEdit)
                .tabItem {
                    Label(text.coursesTab, systemImage: "list.bullet.rectangle")
                }
                .tag(AppTab.courses)

            EventManagementView(eventToEdit: $eventToEdit)
                .tabItem {
                    Label(text.eventsTab, systemImage: "calendar.badge.clock")
                }
                .tag(AppTab.events)

            SettingsView()
                .tabItem {
                    Label(text.settingsTab, systemImage: "gearshape")
                }
                .tag(AppTab.settings)
        }
    }
}

private enum AppTab {
    case schedule
    case courses
    case events
    case settings
}
