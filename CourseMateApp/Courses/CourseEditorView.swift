import SharedCourseKit
import SwiftUI

struct CourseEditorView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CourseDraft
    @State private var originalDraft: CourseDraft
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false

    private let onSave: (Course) -> Void
    private let onDelete: (() -> Void)?
    private let isPresentedModally: Bool
    private let draftPersistenceKey: String
    private let semester: Semester

    init(
        course: Course?,
        semester: Semester,
        isPresentedModally: Bool = true,
        onSave: @escaping (Course) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        let draftPersistenceKey = Self.persistenceKey(course: course, semester: semester)
        let baseDraft = CourseDraft(course: course, semester: semester)
        let initialDraft = DraftPersistence.load(CourseDraft.self, for: draftPersistenceKey) ?? baseDraft
        _draft = State(initialValue: initialDraft)
        _originalDraft = State(initialValue: baseDraft)
        self.draftPersistenceKey = draftPersistenceKey
        self.semester = semester
        self.isPresentedModally = isPresentedModally
        self.onSave = onSave
        self.onDelete = onDelete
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

    private var text: AppText {
        appSettings.text
    }

    private var hasUnsavedChanges: Bool {
        draft != originalDraft
    }

    private var editorContent: some View {
        Form {
            Section(text.basicInfoSection) {
                TextField(text.courseNamePlaceholder, text: $draft.name)
                TextField(text.instructorPlaceholder, text: $draft.instructor)
                Toggle(text.showInScheduleToggle, isOn: $draft.isVisibleInSchedule)
            }

            Section {
                DatePicker(text.startDateTitle, selection: $draft.startsOn, displayedComponents: .date)
                DatePicker(text.endDateTitle, selection: $draft.endsOn, displayedComponents: .date)
            } header: {
                Text(text.courseDurationSection)
            } footer: {
                Text(text.courseDurationFooter)
            }
            .environment(\.timeZone, semester.schoolCalendar().timeZone)

            Section(text.colorSection) {
                ColorPalettePicker(
                    colors: CourseDraft.availableColors,
                    customColorTitle: text.customColorPicker,
                    selection: $draft.colorHex
                )
            }

            Section(text.classTimesSection) {
                if let zone = semester.timeZoneIdentifier, zone != TimeZone.current.identifier {
                    LabeledContent(text.localized("学校时区", "School Time Zone"), value: zone)
                }
                ForEach($draft.occurrences) { $occurrence in
                    OccurrenceEditorRow(occurrence: $occurrence)
                }
                .onDelete { draft.occurrences.remove(atOffsets: $0) }

                Button {
                    draft.occurrences.append(.init(weekday: .monday, startDate: .defaultClassTime, durationMinutes: 90, location: draft.defaultOccurrenceLocation, weekPattern: .everyWeek))
                } label: {
                    Label(text.addClassTimeLabel, systemImage: "plus.circle")
                }
            }

            if !draft.isNewCourse, onDelete != nil {
                Section {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label(text.deleteCourseLabel, systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle(draft.isNewCourse ? text.newCourseTitle : text.editCourseTitle)
        .navigationBarBackButtonHidden(!isPresentedModally && hasUnsavedChanges)
        .interactiveDismissDisabled(hasUnsavedChanges)
        .alert(text.deleteCourseAlertTitle, isPresented: $isConfirmingDelete) {
            Button(text.localized("删除课程，保留事件", "Delete Course, Keep Events"), role: .destructive) {
                onDelete?()
                guard !store.saveFailed else { return }
                DraftPersistence.clear(draftPersistenceKey)
                dismiss()
            }
            if let course = store.catalog.courses.first(where: { $0.id == draft.id }),
               store.catalog.events.contains(where: { $0.courseID == course.id }) {
                Button(text.localized("同时删除关联事件", "Also Delete Events"), role: .destructive) {
                    store.deleteCourse(course, includingEvents: true)
                    guard !store.saveFailed else { return }
                    DraftPersistence.clear(draftPersistenceKey)
                    dismiss()
                }
            }
            Button(text.cancelButton, role: .cancel) {}
        } message: {
            Text(store.courseRemovalMessage(draft.id, text: text))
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
            if isPresentedModally || hasUnsavedChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text.cancelButton) {
                        dismissRespectingChanges()
                    }
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button(text.saveButton) {
                    let existing = store.catalog.courses.first { $0.id == draft.id }
                    let course = draft.makeCourse(preserving: existing, original: originalDraft)
                    onSave(course)
                    guard !store.saveFailed else { return }
                    originalDraft = draft
                    DraftPersistence.clear(draftPersistenceKey)
                    dismiss()
                }
                .disabled(!draft.canSave(calendar: semester.schoolCalendar()))
            }
        }
        .onChange(of: draft) { _, newValue in
            DraftPersistence.save(newValue, for: draftPersistenceKey)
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

    private static func persistenceKey(course: Course?, semester: Semester) -> String {
        if let course {
            return "course.\(course.id.uuidString)"
        }
        return "course.new.\(semester.id.uuidString)"
    }
}

private struct OccurrenceEditorRow: View {
    @EnvironmentObject private var appSettings: AppSettings
    @Binding var occurrence: OccurrenceDraft

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(text.weekdayPickerTitle, selection: $occurrence.weekday) {
                ForEach(Weekday.allCases) { weekday in
                    Text(weekday.fullTitle(language: appSettings.language)).tag(weekday)
                }
            }

            DatePicker(text.startTimeTitle, selection: $occurrence.startDate, displayedComponents: .hourAndMinute)

            TextField(text.locationPlaceholder, text: $occurrence.location)

            TextField(
                text.localized("持续时间（分钟）", "Duration (minutes)"),
                text: $occurrence.durationMinutesText
            )
            .keyboardType(.numberPad)

            if !occurrence.hasValidDuration {
                Text(text.localized("请输入 1 到 1440 之间的分钟数。", "Enter a duration from 1 to 1440 minutes."))
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Picker(text.weekRulePickerTitle, selection: $occurrence.weekPattern) {
                ForEach(WeekPattern.allCases) { pattern in
                    Text(pattern.title(language: appSettings.language)).tag(pattern)
                }
            }

            if occurrence.weekPattern == .custom {
                TextField(text.customWeeksPlaceholder, text: $occurrence.weekNumbersText)
                    .keyboardType(.numbersAndPunctuation)

                Text(text.customWeeksFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CourseDraft: Codable, Equatable {
    static let availableColors = [
        "#2563EB", "#06B6D4", "#14B8A6", "#22C55E", "#A3E635", "#FACC15",
        "#FB923C", "#F43F5E", "#EC4899", "#A855F7", "#6366F1", "#64748B"
    ]

    var id: Course.ID
    var semesterID: Semester.ID
    var name: String
    var location: String
    var instructor: String
    var colorHex: String
    var startsOn: Date
    var endsOn: Date
    var isVisibleInSchedule: Bool
    var occurrences: [OccurrenceDraft]
    var isNewCourse: Bool

    init(course: Course?, semester: Semester) {
        self.id = course?.id ?? UUID()
        self.semesterID = semester.id
        self.name = course?.name ?? ""
        self.location = course?.location ?? ""
        self.instructor = course?.instructor ?? ""
        self.colorHex = course?.colorHex ?? Self.availableColors[0]
        self.startsOn = course?.startsOn ?? semester.startsOn
        self.endsOn = course?.endsOn ?? semester.endsOn
        self.isVisibleInSchedule = course?.isVisibleInSchedule ?? true
        self.occurrences = course?.occurrences.map(OccurrenceDraft.init) ?? [
            OccurrenceDraft(weekday: .monday, startDate: .defaultClassTime, durationMinutes: 90, location: course?.location ?? "", weekPattern: .everyWeek)
        ]
        if let course, !course.location.isEmpty {
            self.occurrences = self.occurrences.map { occurrence in
                var occurrence = occurrence
                if occurrence.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    occurrence.location = course.location
                }
                return occurrence
            }
        }
        self.isNewCourse = course == nil
    }

    func canSave(calendar: Calendar) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && calendar.compare(startsOn, to: endsOn, toGranularity: .day) != .orderedDescending
            && !occurrences.isEmpty
            && occurrences.allSatisfy(\.canSave)
    }

    func makeCourse(preserving existing: Course?, original: CourseDraft) -> Course {
        // The form displays inherited semester dates and rooms. Leave them inherited on unrelated edits.
        let keepLocations = existing != nil && occurrences.map(\.location) == original.occurrences.map(\.location)
        let normalizedOccurrences = occurrences.map { row in
            guard keepLocations, let saved = existing?.occurrences.first(where: { $0.id == row.id }) else {
                return row.courseOccurrence
            }
            if original.occurrences.contains(row) { return saved }
            var changed = row.courseOccurrence
            changed.location = saved.location
            return changed
        }
        let defaultLocation = keepLocations ? location : normalizedOccurrences.first?.location ?? ""

        return Course(
            id: id,
            semesterID: semesterID,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            location: defaultLocation,
            instructor: instructor.trimmingCharacters(in: .whitespacesAndNewlines),
            colorHex: colorHex,
            startsOn: existing != nil && startsOn == original.startsOn ? existing?.startsOn : startsOn,
            endsOn: existing != nil && endsOn == original.endsOn ? existing?.endsOn : endsOn,
            isVisibleInSchedule: isVisibleInSchedule,
            occurrences: normalizedOccurrences
        )
    }

    var defaultOccurrenceLocation: String {
        occurrences.first?.location ?? location
    }
}

private struct OccurrenceDraft: Codable, Identifiable, Equatable {
    var id: UUID
    var weekday: Weekday
    var startDate: Date
    var durationMinutes: Int
    var durationMinutesText: String
    var location: String
    var weekPattern: WeekPattern
    var weekNumbersText: String
    var startPeriod: Int?
    var endPeriod: Int?

    init(
        id: UUID = UUID(),
        weekday: Weekday,
        startDate: Date,
        durationMinutes: Int,
        location: String = "",
        weekPattern: WeekPattern,
        weekNumbers: [Int] = [],
        startPeriod: Int? = nil,
        endPeriod: Int? = nil
    ) {
        self.id = id
        self.weekday = weekday
        self.startDate = startDate
        self.durationMinutes = durationMinutes
        self.durationMinutesText = String(durationMinutes)
        self.location = location
        self.weekPattern = weekPattern
        self.weekNumbersText = Self.formatWeekNumbers(weekNumbers)
        self.startPeriod = startPeriod
        self.endPeriod = endPeriod
    }

    init(occurrence: CourseOccurrence) {
        var calendar = Calendar.current
        calendar.timeZone = .current
        var components = DateComponents()
        components.hour = occurrence.startHour
        components.minute = occurrence.startMinute

        self.id = occurrence.id
        self.weekday = occurrence.weekday
        self.startDate = calendar.date(from: components) ?? .defaultClassTime
        self.durationMinutes = occurrence.durationMinutes
        self.durationMinutesText = String(occurrence.durationMinutes)
        self.location = occurrence.location
        self.weekPattern = occurrence.weekPattern
        self.weekNumbersText = Self.formatWeekNumbers(occurrence.weekNumbers)
        self.startPeriod = occurrence.startPeriod
        self.endPeriod = occurrence.endPeriod
    }

    var canSave: Bool {
        hasValidDuration && (weekPattern != .custom || !parsedWeekNumbers.isEmpty)
    }

    var hasValidDuration: Bool {
        parsedDurationMinutes != nil
    }

    var courseOccurrence: CourseOccurrence {
        let components = Calendar.current.dateComponents([.hour, .minute], from: startDate)
        return CourseOccurrence(
            id: id,
            weekday: weekday,
            startHour: components.hour ?? 8,
            startMinute: components.minute ?? 0,
            durationMinutes: parsedDurationMinutes ?? durationMinutes,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            weekPattern: weekPattern,
            weekNumbers: weekPattern == .custom ? parsedWeekNumbers : [],
            startPeriod: startPeriod,
            endPeriod: endPeriod
        )
    }

    private var parsedWeekNumbers: [Int] {
        CourseImportParser.parseWeekNumbers(weekNumbersText)
    }

    private var parsedDurationMinutes: Int? {
        let trimmed = durationMinutesText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let minutes = Int(trimmed), (1...1440).contains(minutes) else { return nil }
        return minutes
    }

    private static func formatWeekNumbers(_ weekNumbers: [Int]) -> String {
        weekNumbers.map(String.init).joined(separator: ",")
    }
}

private extension Date {
    static var defaultClassTime: Date {
        var components = DateComponents()
        components.hour = 8
        components.minute = 30
        return Calendar.current.date(from: components) ?? Date()
    }
}
