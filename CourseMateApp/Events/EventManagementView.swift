import SharedCourseKit
import SwiftUI

struct EventManagementView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @Binding var eventToEdit: UUID?
    @State private var isAddingCategory = false
    @State private var eventRoute: EventEditorRoute?

    init(eventToEdit: Binding<UUID?> = .constant(nil)) {
        _eventToEdit = eventToEdit
    }

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        NavigationStack {
            List {
                categorySection
                eventSections
            }
            .navigationTitle(text.eventManagementTitle)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isAddingCategory = true
                    } label: {
                        Label(text.addEventCategoryLabel, systemImage: "folder.badge.plus")
                    }
                }
            }
            .sheet(isPresented: $isAddingCategory) {
                EventCategoryEditorView(category: nil) { category in
                    store.upsertEventCategory(category)
                }
            }
            .sheet(item: $eventRoute) { route in
                let semester = route.event == nil ? store.selectedSemester : store.catalog.semesters.first { $0.id == route.event?.semesterID }
                EventEditorView(
                    event: route.event,
                    category: route.category,
                    categories: store.eventCategories,
                    semester: semester,
                    courses: store.catalog.courses.filter { $0.semesterID == semester?.id || $0.id == route.event?.courseID }
                ) { event in
                    store.upsertEvent(event)
                } onDelete: {
                    if let event = route.event {
                        store.deleteEvent(event)
                    }
                }
            }
        }
        .onChange(of: eventToEdit, initial: true) { _, _ in openRequestedEventIfNeeded() }
    }

    private var categorySection: some View {
        Section(text.eventCategoriesSection) {
            if store.eventCategories.isEmpty {
                ContentUnavailableView(
                    text.noEventCategoriesTitle,
                    systemImage: "folder",
                    description: Text(text.noEventCategoriesDescription)
                )
            } else {
                ForEach(store.eventCategories) { category in
                    NavigationLink {
                        EventCategoryEditorView(
                            category: category,
                            isPresentedModally: false
                        ) { updated in
                            store.upsertEventCategory(updated)
                        } onDelete: {
                            store.deleteEventCategory(category)
                        }
                    } label: {
                        EventCategoryRow(category: category)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var eventSections: some View {
        ForEach(store.eventCategories) { category in
            Section {
                Button {
                    eventRoute = EventEditorRoute(category: category)
                } label: {
                    Label("\(text.addEventToCategoryPrefix)\(category.name)", systemImage: "plus.circle")
                }

                let events = store.events(for: category, includeCompleted: !appSettings.hidesCompletedEvents)
                if events.isEmpty {
                    Text(text.noEventsInCategory)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(events) { event in
                        EventRow(
                            event: event,
                            category: category,
                            course: course(for: event),
                            onOpen: {
                                eventRoute = EventEditorRoute(category: category, event: event)
                            },
                            onCompletionChanged: { isCompleted in
                                store.setEventCompleted(event, isCompleted: isCompleted)
                            }
                        )
                    }
                    .onDelete { offsets in
                        if let index = offsets.first { store.pendingDeletion = .event(events[index]) }
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(hex: category.colorHex))
                        .frame(width: 11, height: 11)
                    Text(category.name)
                }
                .foregroundStyle(Color(hex: category.colorHex))
            }
        }
    }

    private func course(for event: CourseEvent) -> Course? {
        guard let courseID = event.courseID else { return nil }
        return store.catalog.courses.first { $0.id == courseID }
    }

    private func openRequestedEventIfNeeded() {
        guard let eventID = eventToEdit else { return }

        defer {
            eventToEdit = nil
        }

        guard let event = store.catalog.events.first(where: { $0.id == eventID }),
              let category = store.catalog.eventCategories.first(where: { $0.id == event.categoryID })
        else { return }

        eventRoute = EventEditorRoute(category: category, event: event)
    }
}

private struct EventCategoryRow: View {
    let category: EventCategory

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color(hex: category.colorHex))
                .frame(width: 32, height: 32)

            Text(category.name)
                .font(.headline)

            Spacer()
        }
        .padding(.vertical, 4)
    }
}

private struct EventRow: View {
    @EnvironmentObject private var appSettings: AppSettings
    let event: CourseEvent
    let category: EventCategory
    let course: Course?
    var onOpen: (() -> Void)? = nil
    let onCompletionChanged: (Bool) -> Void

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        HStack(spacing: 12) {
            if let onOpen {
                Button(action: onOpen) {
                    rowContent
                }
                .buttonStyle(.plain)
            } else {
                rowContent
            }

            Spacer(minLength: 8)

            Button {
                onCompletionChanged(!event.isCompleted)
            } label: {
                Image(systemName: event.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(event.isCompleted ? Color(hex: category.colorHex) : .secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(event.isCompleted ? text.completedEventAccessibility : text.pendingEventAccessibility)
        }
        .padding(.vertical, 4)
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            Image(systemName: category.symbolName)
                .font(.title3)
                .foregroundStyle(event.isCompleted ? .secondary : Color(hex: category.colorHex))

            VStack(alignment: .leading, spacing: 4) {
                Text(event.title)
                    .font(.headline)
                    .strikethrough(event.isCompleted)
                    .foregroundStyle(.primary)

                detailLines

                if !event.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(event.notes)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }

    private var detailLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                Text(timeText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            } icon: {
                Image(systemName: "clock")
            }
            .font(.caption)
            .foregroundStyle(isOverdue ? .red : .secondary)

            if !metadataText.isEmpty {
                Label {
                    Text(metadataText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: metadataIcon)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var metadataText: String {
        var parts: [String] = []
        if let course {
            parts.append(course.name)
        }
        if !event.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(event.location)
        }
        return parts.joined(separator: " · ")
    }

    private var metadataIcon: String {
        if !event.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "mappin.and.ellipse"
        }
        return "book.closed"
    }

    private var isOverdue: Bool {
        !event.isCompleted && event.effectiveEndDate < Date()
    }

    private var timeText: String {
        guard let endsAt = event.endsAt, endsAt > event.happensAt else {
            return text.abbreviatedDateTime(event.happensAt)
        }

        return "\(text.abbreviatedDateTime(event.happensAt)) - \(endsAt.formatted(.dateTime.hour().minute().locale(text.locale)))"
    }
}

private struct EventCategoryEditorView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EventCategoryDraft
    @State private var originalDraft: EventCategoryDraft
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false

    private let onSave: (EventCategory) -> Void
    private let onDelete: (() -> Void)?
    private let isPresentedModally: Bool
    private let draftPersistenceKey: String

    init(
        category: EventCategory?,
        isPresentedModally: Bool = true,
        onSave: @escaping (EventCategory) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        let draftPersistenceKey = Self.persistenceKey(category: category)
        let baseDraft = EventCategoryDraft(category: category)
        let initialDraft = DraftPersistence.load(EventCategoryDraft.self, for: draftPersistenceKey) ?? baseDraft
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
            Section(text.basicInfoSection) {
                TextField(text.eventCategoryNamePlaceholder, text: $draft.name)
            }

            Section(text.colorSection) {
                ColorPalettePicker(
                    colors: EventCategoryDraft.availableColors,
                    customColorTitle: text.customColorPicker,
                    selection: $draft.colorHex
                )
            }

            Section(text.eventDisplaySection) {
                Toggle(text.showEventsInTimetableToggle, isOn: $draft.isVisibleInTimetable)
                Toggle(text.showEventsInWidgetToggle, isOn: $draft.isVisibleInWidget)
                Toggle(text.showEventsOnWatchToggle, isOn: $draft.isVisibleOnWatch)
            }

            Section(text.eventIconSection) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(EventCategoryDraft.availableSymbols, id: \.self) { symbol in
                        Button {
                            draft.symbolName = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.headline)
                                .foregroundStyle(draft.symbolName == symbol ? .white : Color(hex: draft.colorHex))
                                .frame(width: 38, height: 38)
                                .background {
                                    if draft.symbolName == symbol {
                                        Circle().fill(Color(hex: draft.colorHex))
                                    } else {
                                        Circle().fill(Color(.secondarySystemGroupedBackground))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !draft.isNewCategory {
                Section(text.historicalEventsSection) {
                    let events = store.historicalEvents(for: draft.makeCategory())
                    if events.isEmpty {
                        Text(text.noHistoricalEvents)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(events) { event in
                            EventRow(
                                event: event,
                                category: draft.makeCategory(),
                                course: course(for: event),
                                onCompletionChanged: { isCompleted in
                                    store.setEventCompleted(event, isCompleted: isCompleted)
                                }
                            )
                        }
                    }
                }
            }

            if !draft.isNewCategory, onDelete != nil {
                Section {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label(text.deleteEventCategoryLabel, systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle(draft.isNewCategory ? text.newEventCategoryTitle : text.editEventCategoryTitle)
        .interactiveDismissDisabled(hasUnsavedChanges)
        .alert(text.deleteEventCategoryAlertTitle, isPresented: $isConfirmingDelete) {
            Button(text.deleteButton, role: .destructive) {
                onDelete?()
                guard !store.saveFailed else { return }
                DraftPersistence.clear(draftPersistenceKey)
                dismiss()
            }
            Button(text.cancelButton, role: .cancel) {}
        } message: {
            let count = store.catalog.events.filter { $0.categoryID == draft.id }.count
            Text(text.localized("将同时删除该分类下的 \(count) 个事件。", "This will also remove \(count) events."))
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
                    onSave(draft.makeCategory())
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

    private func course(for event: CourseEvent) -> Course? {
        guard let courseID = event.courseID else { return nil }
        return store.catalog.courses.first { $0.id == courseID }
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

    private static func persistenceKey(category: EventCategory?) -> String {
        if let category {
            return "eventCategory.\(category.id.uuidString)"
        }
        return "eventCategory.new"
    }
}

private struct EventEditorView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EventDraft
    @State private var originalDraft: EventDraft
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false

    private let categories: [EventCategory]
    private let semester: Semester?
    private let courses: [Course]
    private let onSave: (CourseEvent) -> Void
    private let onDelete: (() -> Void)?
    private let draftPersistenceKey: String

    init(
        event: CourseEvent?,
        category: EventCategory,
        categories: [EventCategory],
        semester: Semester?,
        courses: [Course],
        onSave: @escaping (CourseEvent) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        let oldKey = Self.persistenceKey(event: event, category: category)
        let draftPersistenceKey = event == nil ? oldKey + "." + (semester?.id.uuidString ?? "none") : oldKey
        let baseDraft = EventDraft(event: event, category: category, semester: semester)
        if event == nil, let legacy = DraftPersistence.load(EventDraft.self, for: oldKey),
           legacy.semesterID == semester?.id, DraftPersistence.load(EventDraft.self, for: draftPersistenceKey) == nil {
            DraftPersistence.save(legacy, for: draftPersistenceKey)
            if DraftPersistence.load(EventDraft.self, for: draftPersistenceKey) != nil { DraftPersistence.clear(oldKey) }
        }
        var initialDraft = DraftPersistence.load(EventDraft.self, for: draftPersistenceKey) ?? baseDraft
        initialDraft.semesterID = baseDraft.semesterID
        if !courses.contains(where: { $0.id == initialDraft.courseID }) { initialDraft.courseID = nil }
        _draft = State(initialValue: initialDraft)
        _originalDraft = State(initialValue: baseDraft)
        self.draftPersistenceKey = draftPersistenceKey
        self.categories = categories
        self.semester = semester
        self.courses = courses
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var text: AppText {
        appSettings.text
    }

    private var hasUnsavedChanges: Bool {
        draft != originalDraft
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(text.basicInfoSection) {
                    TextField(text.eventTitlePlaceholder, text: $draft.title)

                    Picker(text.eventTypePickerTitle, selection: $draft.categoryID) {
                        ForEach(categories) { category in
                            Label(category.name, systemImage: category.symbolName)
                                .tag(category.id)
                        }
                    }

                    Picker(text.eventTimeModePickerTitle, selection: $draft.timeMode) {
                        Text(text.eventPointTimeOption).tag(EventTimeMode.point)
                        Text(text.eventDurationTimeOption).tag(EventTimeMode.duration)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.timeMode) { _, newValue in
                        draft.alignEndDate(for: newValue)
                    }

                    DatePicker(
                        draft.timeMode == .duration ? text.eventStartTimePickerTitle : text.eventTimePickerTitle,
                        selection: $draft.happensAt,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .onChange(of: draft.happensAt) { _, _ in
                        draft.alignEndDate(for: draft.timeMode)
                    }

                    if draft.timeMode == .duration {
                        DatePicker(text.eventEndTimePickerTitle, selection: $draft.endsAt, displayedComponents: [.date, .hourAndMinute])
                            .onChange(of: draft.endsAt) { _, _ in
                                draft.alignEndDate(for: .duration)
                            }
                    }

                    Picker(text.linkedCoursePickerTitle, selection: $draft.courseID) {
                        Text(text.noLinkedCourseTitle).tag(Optional<Course.ID>.none)
                        ForEach(courses) { course in
                            Text(course.name).tag(Optional(course.id))
                        }
                    }

                    TextField(text.locationPlaceholder, text: $draft.location)
                    Toggle(text.eventCompletedToggle, isOn: $draft.isCompleted)
                }

                Section {
                    TextField(text.eventNotesPlaceholder, text: $draft.notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                if !draft.isNewEvent, onDelete != nil {
                    Section {
                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label(text.deleteEventLabel, systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(draft.isNewEvent ? text.newEventTitle : text.editEventTitle)
            .interactiveDismissDisabled(hasUnsavedChanges)
            .alert(text.deleteEventAlertTitle, isPresented: $isConfirmingDelete) {
                Button(text.deleteButton, role: .destructive) {
                    onDelete?()
                    guard !store.saveFailed else { return }
                    DraftPersistence.clear(draftPersistenceKey)
                    dismiss()
                }
                Button(text.cancelButton, role: .cancel) {}
            } message: {
                Text(text.deleteEventMessage)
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
                ToolbarItem(placement: .cancellationAction) {
                    Button(text.cancelButton) {
                        dismissRespectingChanges()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(text.saveButton) {
                        let event = draft.makeEvent(semester: semester)
                        onSave(event)
                        guard !store.saveFailed else { return }
                        originalDraft = draft
                        DraftPersistence.clear(draftPersistenceKey)
                        dismiss()
                    }
                    .disabled(!draft.canSave || !categories.contains(where: { $0.id == draft.categoryID }) || (draft.courseID != nil && !courses.contains(where: { $0.id == draft.courseID && $0.semesterID == draft.semesterID })))
                }
            }
            .onChange(of: draft) { _, newValue in
                DraftPersistence.save(newValue, for: draftPersistenceKey)
            }
        }
    }

    private func dismissRespectingChanges() {
        if hasUnsavedChanges {
            isConfirmingDiscard = true
        } else {
            DraftPersistence.clear(draftPersistenceKey)
            dismiss()
        }
    }

    private static func persistenceKey(event: CourseEvent?, category: EventCategory) -> String {
        if let event {
            return "event.\(event.id.uuidString)"
        }
        return "event.new.\(category.id.uuidString)"
    }
}

private struct EventEditorRoute: Identifiable {
    let id = UUID()
    var category: EventCategory
    var event: CourseEvent?
}

private enum EventTimeMode: String, Codable, CaseIterable, Identifiable {
    case point
    case duration

    var id: String { rawValue }
}

private struct EventCategoryDraft: Codable, Equatable {
    static let availableColors = [
        "#2563EB", "#06B6D4", "#14B8A6", "#22C55E", "#A3E635", "#FACC15",
        "#FB923C", "#F43F5E", "#EC4899", "#A855F7", "#6366F1", "#64748B"
    ]

    static let availableSymbols = [
        "calendar.badge.clock",
        "doc.text.magnifyingglass",
        "square.and.pencil",
        "book.closed",
        "graduationcap",
        "pencil.and.list.clipboard",
        "bell",
        "flag",
        "folder",
        "star"
    ]

    var id: EventCategory.ID
    var name: String
    var colorHex: String
    var symbolName: String
    var isVisibleInTimetable: Bool
    var isVisibleInWidget: Bool
    var isVisibleOnWatch: Bool
    var isNewCategory: Bool

    init(category: EventCategory?) {
        self.id = category?.id ?? UUID()
        self.name = category?.name ?? ""
        self.colorHex = category?.colorHex ?? Self.availableColors[0]
        self.symbolName = category?.symbolName ?? Self.availableSymbols[0]
        self.isVisibleInTimetable = category?.isVisibleInTimetable ?? false
        self.isVisibleInWidget = category?.isVisibleInWidget ?? false
        self.isVisibleOnWatch = category?.isVisibleOnWatch ?? false
        self.isNewCategory = category == nil
    }

    var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func makeCategory() -> EventCategory {
        EventCategory(
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            colorHex: colorHex,
            symbolName: symbolName,
            isVisibleInTimetable: isVisibleInTimetable,
            isVisibleInWidget: isVisibleInWidget,
            isVisibleOnWatch: isVisibleOnWatch
        )
    }
}

private struct EventDraft: Codable, Equatable {
    var id: CourseEvent.ID
    var categoryID: EventCategory.ID
    var semesterID: Semester.ID?
    var courseID: Course.ID?
    var title: String
    var happensAt: Date
    var endsAt: Date
    var timeMode: EventTimeMode
    var location: String
    var notes: String
    var isCompleted: Bool
    var isNewEvent: Bool

    init(event: CourseEvent?, category: EventCategory, semester: Semester?) {
        self.id = event?.id ?? UUID()
        self.categoryID = event?.categoryID ?? category.id
        self.semesterID = event?.semesterID ?? semester?.id
        self.courseID = event?.courseID
        self.title = event?.title ?? ""
        self.happensAt = event?.happensAt ?? Date()
        self.endsAt = event?.endsAt ?? Calendar.current.date(byAdding: .hour, value: 1, to: event?.happensAt ?? Date()) ?? Date()
        self.timeMode = event?.endsAt == nil ? .point : .duration
        self.location = event?.location ?? ""
        self.notes = event?.notes ?? ""
        self.isCompleted = event?.isCompleted ?? false
        self.isNewEvent = event == nil
    }

    var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (timeMode == .point || endsAt > happensAt)
    }

    mutating func alignEndDate(for mode: EventTimeMode) {
        guard mode == .duration else { return }
        if endsAt <= happensAt {
            endsAt = Calendar.current.date(byAdding: .hour, value: 1, to: happensAt)
                ?? happensAt.addingTimeInterval(60 * 60)
        }
    }

    func makeEvent(semester: Semester?) -> CourseEvent {
        CourseEvent(
            id: id,
            categoryID: categoryID,
            semesterID: semesterID ?? semester?.id,
            courseID: courseID,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            happensAt: happensAt,
            endsAt: timeMode == .duration ? endsAt : nil,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            isCompleted: isCompleted
        )
    }
}
