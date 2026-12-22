import SharedCourseKit
import SwiftUI

struct SemesterEditorView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SemesterDraft
    @State private var originalDraft: SemesterDraft
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false

    let onSave: (Semester) -> Void
    let onDelete: (() -> Void)?
    let isPresentedModally: Bool
    private let draftPersistenceKey: String

    init(
        semester: Semester?,
        isPresentedModally: Bool = true,
        onSave: @escaping (Semester) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        let draftPersistenceKey = Self.persistenceKey(semester: semester)
        let baseDraft = SemesterDraft(semester: semester)
        let initialDraft = DraftPersistence.load(SemesterDraft.self, for: draftPersistenceKey) ?? baseDraft
        _draft = State(initialValue: initialDraft)
        _originalDraft = State(initialValue: baseDraft)
        self.draftPersistenceKey = draftPersistenceKey
        self.isPresentedModally = isPresentedModally
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        if isPresentedModally {
            NavigationStack {
                editorContent
            }
        } else {
            editorContent
        }
    }

    private var editorContent: some View {
        Form {
            Section(text.semesterInfoSection) {
                TextField(text.semesterNamePlaceholder, text: $draft.title)
                DatePicker(text.startDateTitle, selection: $draft.startsOn, displayedComponents: .date)
                DatePicker(text.endDateTitle, selection: $draft.endsOn, displayedComponents: .date)
            }
            .environment(\.timeZone, draft.calendar.timeZone)

            Section {
                NavigationLink {
                    SchoolTimeZonePicker(selection: $draft.timeZoneIdentifier)
                } label: {
                    LabeledContent(text.localized("学校时区", "School Time Zone"),
                                   value: draft.timeZoneIdentifier == nil
                                       ? text.localized("跟随设备", "Follow Device") : text.city(for: draft.calendar.timeZone))
                }
                Picker(text.localized("周次起算日", "Academic Week Starts"), selection: $draft.firstWeekday) {
                    Text(text.localized("开学日", "First Day of Term")).tag(Weekday?.none)
                    Text(text.localized("周一", "Monday")).tag(Optional(Weekday.monday))
                    Text(text.localized("周日", "Sunday")).tag(Optional(Weekday.sunday))
                }
                .accessibilityValue(draft.firstWeekday?.shortTitle(language: appSettings.language)
                                    ?? text.localized("开学日", "First Day of Term"))
                let weeks = CourseSchedule.firstThreeWeeks(of: draft.makeSemester(defaultTitle: text.newSemesterTitle))
                ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                    LabeledContent(text.localized("第 \(index + 1) 周", "Week \(index + 1)")) {
                        Text(text.dateRange(week.start, week.end.addingTimeInterval(-1), zone: draft.calendar.timeZone))
                            .font(.footnote)
                    }
                }
            } header: {
                Text(text.localized("排课规则", "Class Schedule Rules"))
            } footer: {
                Text(text.localized("选择学校所在时区后，课程按学校时间排课，周课表按设备时间显示。修改前请核对开学日期和周次，单双周课会随之调整。", "Class times use the school time zone. The timetable shows device time. Check the start date and week numbers before changing odd and even weeks."))
            }

            Section(text.semesterScheduleSection) {
                if draft.wasActive {
                    Label(text.shownInScheduleLabel, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Toggle(text.activeSemesterToggle, isOn: $draft.isActive)
                }
            }

            if !draft.isNewSemester, onDelete != nil {
                Section {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label(text.deleteSemesterLabel, systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle(draft.isNewSemester ? text.newSemesterTitle : text.editSemesterTitle)
        .interactiveDismissDisabled(hasUnsavedChanges)
        .alert(text.localized("未能保存学期，请检查存储空间和共享组。", "Could not save. Check available space and App Group access."),
               isPresented: $store.saveFailed) { Button(text.doneButton) {} }
        .alert(text.deleteSemesterAlertTitle, isPresented: $isConfirmingDelete) {
            Button(text.deleteButton, role: .destructive) {
                onDelete?()
                guard !store.saveFailed else { return }
                DraftPersistence.clear(draftPersistenceKey)
                dismiss()
            }
            Button(text.cancelButton, role: .cancel) {}
        } message: {
            Text(store.semesterRemovalMessage(draft.id, text: text))
        }
        .alert(text.discardChangesAlertTitle, isPresented: $isConfirmingDiscard) {
            Button(text.discardChangesButton, role: .destructive) {
                DraftPersistence.clear(draftPersistenceKey)
                dismiss()
            }
            Button(text.cancelButton, role: .cancel) {}
        } message: {
            Text(text.discardChangesMessage)
        }
        .toolbar {
            if isPresentedModally {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text.cancelButton) {
                        dismissRespectingChanges()
                    }
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button(text.saveButton) {
                    onSave(draft.makeSemester(defaultTitle: text.newSemesterTitle))
                    guard !store.saveFailed else { return }
                    originalDraft = draft
                    DraftPersistence.clear(draftPersistenceKey)
                    dismiss()
                }
                .disabled(!draft.canSave)
            }
        }
        .onChange(of: draft) { _, newValue in
            DraftPersistence.save(newValue, for: draftPersistenceKey)
        }
    }

    private var hasUnsavedChanges: Bool {
        draft != originalDraft
    }

    private func dismissRespectingChanges() {
        if hasUnsavedChanges {
            isConfirmingDiscard = true
        } else {
            DraftPersistence.clear(draftPersistenceKey)
            dismiss()
        }
    }

    private static func persistenceKey(semester: Semester?) -> String {
        if let semester {
            return "semester.\(semester.id.uuidString)"
        }
        return "semester.new"
    }
}

private struct SchoolTimeZonePicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @Binding var selection: String?
    @State private var search = ""
    @State private var cities: [City] = []

    private struct City: Identifiable {
        let id: String
        let name: String
    }

    private var text: AppText { settings.text }
    private var matches: [City] {
        let current = TimeZone.current.identifier
        guard !search.isEmpty else { return cities.filter { $0.id != current } }
        return cities.filter {
            $0.name.localizedCaseInsensitiveContains(search) ||
            $0.id.localizedCaseInsensitiveContains(search) ||
            $0.id.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        List {
            if search.isEmpty {
                Section {
                    option(nil, title: text.localized("跟随设备", "Follow Device"))
                    option(TimeZone.current.identifier,
                           title: text.localized("固定为当前时区", "Use Current Time Zone") + " · " + text.city(for: .current))
                }
            }
            Section {
                ForEach(matches) { city in
                    option(city.id, title: city.name)
                }
            }
        }
        .navigationTitle(text.localized("学校时区", "School Time Zone"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: text.localized("搜索城市或时区", "Search cities or time zones"))
        .task(id: settings.language) {
            cities = TimeZone.knownTimeZoneIdentifiers.compactMap { id in
                guard let zone = TimeZone(identifier: id) else { return nil }
                return City(id: id, name: text.city(for: zone))
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private func option(_ id: String?, title: String) -> some View {
        Button {
            selection = id
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).foregroundStyle(.primary)
                    if let id { Text(id).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if selection == id { Image(systemName: "checkmark") }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selection == id ? .isSelected : [])
    }
}

private struct SemesterDraft: Codable, Equatable {
    var id: Semester.ID
    var title: String
    var startsOn: Date
    var endsOn: Date
    var isActive: Bool
    var wasActive: Bool
    var isNewSemester: Bool
    var timeZoneIdentifier: String?
    var firstWeekday: Weekday?

    init(semester: Semester?) {
        self.id = semester?.id ?? UUID()
        self.title = semester?.title ?? ""
        self.startsOn = semester?.startsOn ?? Date()
        self.endsOn = semester?.endsOn ?? Calendar.current.date(byAdding: .month, value: 4, to: Date()) ?? Date()
        self.isActive = semester?.isActive ?? false
        self.wasActive = semester?.isActive ?? false
        self.isNewSemester = semester == nil
        timeZoneIdentifier = semester == nil ? TimeZone.current.identifier : semester?.timeZoneIdentifier
        firstWeekday = semester == nil ? .monday : semester?.firstWeekday
    }

    var calendar: Calendar { makeSemester(defaultTitle: "").schoolCalendar() }

    var canSave: Bool {
        calendar.compare(startsOn, to: endsOn, toGranularity: .day) != .orderedDescending
    }

    func displayTitle(defaultTitle: String) -> String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? defaultTitle : trimmedTitle
    }

    func makeSemester(defaultTitle: String) -> Semester {
        Semester(
            id: id,
            title: displayTitle(defaultTitle: defaultTitle),
            startsOn: startsOn,
            endsOn: endsOn,
            isActive: isActive || wasActive,
            timeZoneIdentifier: timeZoneIdentifier,
            firstWeekday: firstWeekday
        )
    }
}
