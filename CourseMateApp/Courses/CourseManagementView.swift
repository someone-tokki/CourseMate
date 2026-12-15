import SharedCourseKit
import Foundation
import SwiftUI

struct CourseManagementView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @Binding var courseToEdit: UUID?
    @State private var navigationPath: [UUID] = []
    @State private var isAddingCourse = false
    @State private var isAddingSemester = false
    @State private var isAddingReplacementClass = false
    @State private var currentDate = Date()

    init(courseToEdit: Binding<UUID?> = .constant(nil)) {
        _courseToEdit = courseToEdit
    }

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                semesterSection
                courseSection
                replacementClassSection
                academicCalendarSection
            }
            .navigationTitle(text.courseManagementTitle)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isAddingSemester = true
                    } label: {
                        Label(text.addSemesterLabel, systemImage: "calendar.badge.plus")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isAddingCourse = true
                    } label: {
                        Label(text.addCourseLabel, systemImage: "plus")
                    }
                    .disabled(store.selectedSemester == nil)
                }
            }
            .sheet(isPresented: $isAddingCourse) {
                if let semester = store.selectedSemester {
                    CourseEditorView(course: nil, semester: semester) { course in
                        store.upsertCourse(course)
                    }
                }
            }
            .sheet(isPresented: $isAddingSemester) {
                SemesterEditorView(semester: nil) { semester in
                    store.addSemester(title: semester.title, startsOn: semester.startsOn, endsOn: semester.endsOn, isActive: semester.isActive)
                }
            }
            .sheet(isPresented: $isAddingReplacementClass) {
                if let semester = store.selectedSemester {
                    ReplacementClassEditorView(
                        replacementClass: nil,
                        semester: semester,
                        courses: store.coursesForSelectedSemester
                    ) { replacementClass in
                        store.upsertReplacementClass(replacementClass)
                    }
                }
            }
            .navigationDestination(for: UUID.self) { courseID in
                if let course = course(for: courseID) {
                    CourseEditorView(course: course, semester: semester(for: course), isPresentedModally: false) { updated in
                        store.upsertCourse(updated)
                    } onDelete: {
                        store.deleteCourse(course)
                    }
                    .id(courseID)
                } else {
                    ContentUnavailableView(text.courseNotFoundTitle, systemImage: "questionmark.folder", description: Text(text.courseNotFoundDescription))
                }
            }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { date in
                currentDate = date
            }
        }
        .onChange(of: courseToEdit, initial: true) { _, _ in openRequestedCourseIfNeeded() }
    }

    private var replacementClassSection: some View {
        Section(text.replacementClassesSection) {
            if store.coursesForSelectedSemester.isEmpty {
                ContentUnavailableView(text.cannotSetReplacementTitle, systemImage: "calendar.badge.exclamationmark", description: Text(text.cannotSetReplacementDescription))
            } else {
                Button {
                    isAddingReplacementClass = true
                } label: {
                    Label(text.addReplacementClassLabel, systemImage: "calendar.badge.plus")
                }

                if visibleReplacementClasses.isEmpty {
                    Text(text.noReplacementClasses)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(visibleReplacementClasses) { replacementClass in
                        NavigationLink {
                            ReplacementClassEditorView(
                                replacementClass: replacementClass,
                                semester: store.selectedSemester,
                                courses: store.coursesForSelectedSemester,
                                isPresentedModally: false
                            ) { updated in
                                store.upsertReplacementClass(updated)
                            } onDelete: {
                                store.deleteReplacementClass(replacementClass)
                            }
                        } label: {
                            ReplacementClassRow(
                                replacementClass: replacementClass,
                                course: course(for: replacementClass)
                            )
                        }
                    }
                    .onDelete { offsets in
                        if let index = offsets.first { store.pendingDeletion = .replacement(visibleReplacementClasses[index]) }
                    }
                }
            }
        }
    }

    private func course(for replacementClass: ReplacementClass) -> Course? {
        store.catalog.courses.first { $0.id == replacementClass.courseID }
    }

    private var visibleReplacementClasses: [ReplacementClass] {
        guard let selectedSemester = store.selectedSemester else { return [] }
        return store.catalog.replacementClasses
            .filter { $0.semesterID == selectedSemester.id }
            .filter { $0.startsAt.addingTimeInterval(TimeInterval($0.durationMinutes * 60)) > currentDate }
            .sorted { $0.startsAt < $1.startsAt }
    }

    private var academicCalendarSection: some View {
        Section {
            NavigationLink {
                CalendarDateMarkerManagementView(
                    title: text.localized("节假日 / 停课日", "Holiday / No Class Days"),
                    addButtonTitle: text.localized("添加节假日 / 停课日", "Add Holiday / No Class Day"),
                    emptyTitle: text.localized("暂无节假日 / 停课日", "No Holiday / No Class Days"),
                    emptyDescription: text.localized("添加后可用于记录停课或放假日期。", "Add dates for holidays or no-class days."),
                    systemImage: "calendar.badge.exclamationmark",
                    markersKeyPath: \.holidayDates
                )
            } label: {
                academicCalendarRow(
                    title: text.localized("节假日 / 停课日", "Holiday / No Class Days"),
                    count: appSettings.holidayDates.count,
                    systemImage: "calendar.badge.exclamationmark"
                )
            }

            NavigationLink {
                CalendarDateMarkerManagementView(
                    title: text.localized("补课日", "Make-up Class Days"),
                    addButtonTitle: text.localized("添加补课日", "Add Make-up Day"),
                    emptyTitle: text.localized("暂无补课日", "No Make-up Class Days"),
                    emptyDescription: text.localized("添加后可用于记录需要补课的日期。", "Add dates for make-up class days."),
                    systemImage: "calendar.badge.plus",
                    markersKeyPath: \.makeUpDates
                )
            } label: {
                academicCalendarRow(
                    title: text.localized("补课日", "Make-up Class Days"),
                    count: appSettings.makeUpDates.count,
                    systemImage: "calendar.badge.plus"
                )
            }

            NavigationLink {
                ExamWeekManagementView()
            } label: {
                academicCalendarRow(
                    title: text.localized("考试周", "Exam Weeks"),
                    count: appSettings.examWeeks.count,
                    systemImage: "calendar.badge.clock"
                )
            }
        } header: {
            Text(text.localized("校历与假期", "Academic Calendar"))
        }
    }

    private func course(for courseID: UUID) -> Course? {
        store.catalog.courses.first { $0.id == courseID }
    }

    private var semesterSection: some View {
        Section(text.semesterSection) {
            if store.catalog.semesters.isEmpty {
                ContentUnavailableView(text.noSemestersTitle, systemImage: "calendar", description: Text(text.noSemestersDescription))
            } else {
                Picker(text.currentSemesterPicker, selection: $store.selectedSemesterID) {
                    ForEach(store.catalog.semesters) { semester in
                        Text(semester.title).tag(Optional(semester.id))
                    }
                }

                if let selected = store.selectedSemester {
                    NavigationLink {
                        SemesterEditorView(semester: selected, isPresentedModally: false) { updated in
                            store.updateSemester(updated)
                        } onDelete: {
                            store.deleteSemester(selected)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(selected.title)
                                    .font(.headline)
                                Text(text.dateRange(selected.startsOn, selected.endsOn))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if selected.isActive {
                                Label(text.shownInScheduleLabel, systemImage: "checkmark.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                            } else {
                                Text(text.setAsScheduleButton)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private var courseSection: some View {
        Section(text.coursesSection) {
            if store.coursesForSelectedSemester.isEmpty {
                ContentUnavailableView(text.noCoursesTitle, systemImage: "books.vertical", description: Text(text.noCoursesDescription))
            } else {
                ForEach(store.coursesForSelectedSemester) { course in
                    NavigationLink(value: course.id) {
                        CourseRow(course: course) { isVisible in
                            store.toggleCourseVisibility(course, isVisible: isVisible)
                        }
                    }
                }
                .onDelete { offsets in
                    if let index = offsets.first { store.pendingDeletion = .course(store.coursesForSelectedSemester[index]) }
                }
            }
        }
    }

    private func semester(for course: Course) -> Semester {
        store.catalog.semesters.first { $0.id == course.semesterID }
            ?? store.selectedSemester
            ?? Semester(title: text.unknownSemesterTitle, startsOn: course.startsOn ?? Date(), endsOn: course.endsOn ?? Date())
    }

    private func openRequestedCourseIfNeeded() {
        guard let courseID = courseToEdit else { return }

        defer {
            courseToEdit = nil
        }

        guard let course = course(for: courseID) else { return }
        store.selectedSemesterID = course.semesterID

        if navigationPath.last != courseID {
            navigationPath = [courseID]
        }
    }

    private func academicCalendarRow(title: String, count: Int, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.blue)
                .frame(width: 24)

            Text(title)

            Spacer()

            Text(text.localized("\(count) 项", "\(count) items"))
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct CalendarDateMarkerManagementView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @State private var selectedDate = Date()

    let title: String
    let addButtonTitle: String
    let emptyTitle: String
    let emptyDescription: String
    let systemImage: String
    let markersKeyPath: ReferenceWritableKeyPath<AppSettings, [CalendarDateMarker]>

    private var text: AppText {
        appSettings.text
    }

    private var selectedStartOfDay: Date {
        Calendar.current.startOfDay(for: selectedDate)
    }

    private var sortedMarkers: [CalendarDateMarker] {
        appSettings[keyPath: markersKeyPath].sorted { $0.date < $1.date }
    }

    private var alreadyExists: Bool {
        appSettings[keyPath: markersKeyPath].contains { marker in
            Calendar.current.isDate(marker.date, inSameDayAs: selectedStartOfDay)
        }
    }

    var body: some View {
        Form {
            Section {
                DatePicker(text.localized("日期", "Date"), selection: $selectedDate, displayedComponents: .date)

                Button {
                    addMarker()
                } label: {
                    Label(addButtonTitle, systemImage: "plus.circle")
                }
                .disabled(alreadyExists)
            } footer: {
                if alreadyExists {
                    Text(text.localized("这个日期已经添加过。", "This date has already been added."))
                }
            }

            Section {
                if sortedMarkers.isEmpty {
                    ContentUnavailableView(emptyTitle, systemImage: systemImage, description: Text(emptyDescription))
                } else {
                    ForEach(sortedMarkers) { marker in
                        Label(text.longDate(marker.date), systemImage: systemImage)
                    }
                    .onDelete(perform: deleteMarkers)
                }
            } header: {
                Text(text.localized("已添加", "Added"))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !sortedMarkers.isEmpty {
                EditButton()
            }
        }
    }

    private func addMarker() {
        guard !alreadyExists else { return }
        var markers = appSettings[keyPath: markersKeyPath]
        markers.append(CalendarDateMarker(date: selectedStartOfDay))
        appSettings[keyPath: markersKeyPath] = markers
    }

    private func deleteMarkers(_ offsets: IndexSet) {
        let ids = offsets.map { sortedMarkers[$0].id }
        var markers = appSettings[keyPath: markersKeyPath]
        markers.removeAll { ids.contains($0.id) }
        appSettings[keyPath: markersKeyPath] = markers
    }
}

@MainActor
private struct ExamWeekManagementView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @State private var title = ""
    @State private var startsOn = Date()
    @State private var endsOn = Calendar.current.date(byAdding: .day, value: 6, to: Date()) ?? Date()
    @State private var showsCourses = true

    private var text: AppText {
        appSettings.text
    }

    private var normalizedStartsOn: Date {
        Calendar.current.startOfDay(for: min(startsOn, endsOn))
    }

    private var normalizedEndsOn: Date {
        Calendar.current.startOfDay(for: max(startsOn, endsOn))
    }

    private var sortedExamWeeks: [ExamWeekRange] {
        appSettings.examWeeks.sorted {
            if Calendar.current.isDate($0.startsOn, inSameDayAs: $1.startsOn) {
                return $0.endsOn < $1.endsOn
            }
            return $0.startsOn < $1.startsOn
        }
    }

    private var defaultExamWeekTitle: String {
        text.localized("考试周 \(appSettings.examWeeks.count + 1)", "Exam Week \(appSettings.examWeeks.count + 1)")
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var proposedTitle: String {
        trimmedTitle.isEmpty ? defaultExamWeekTitle : trimmedTitle
    }

    private var exactDuplicateExists: Bool {
        appSettings.examWeeks.contains { week in
            Calendar.current.isDate(week.startsOn, inSameDayAs: normalizedStartsOn)
                && Calendar.current.isDate(week.endsOn, inSameDayAs: normalizedEndsOn)
        }
    }

    private var overlappingWeek: ExamWeekRange? {
        appSettings.examWeeks.first { week in
            normalizedStartsOn <= Calendar.current.startOfDay(for: week.endsOn)
                && normalizedEndsOn >= Calendar.current.startOfDay(for: week.startsOn)
                && !(Calendar.current.isDate(week.startsOn, inSameDayAs: normalizedStartsOn)
                     && Calendar.current.isDate(week.endsOn, inSameDayAs: normalizedEndsOn))
        }
    }

    private var canAddExamWeek: Bool {
        !exactDuplicateExists && overlappingWeek == nil
    }

    var body: some View {
        Form {
            Section {
                TextField(text.localized("名称（可选）", "Name (Optional)"), text: $title)
                DatePicker(text.localized("开始", "Starts"), selection: $startsOn, displayedComponents: .date)
                DatePicker(text.localized("结束", "Ends"), selection: $endsOn, displayedComponents: .date)
                Toggle(text.localized("考试周课表显示课程", "Show Courses During Exam Week"), isOn: $showsCourses)

                Button {
                    addExamWeek()
                } label: {
                    Label(text.localized("添加考试周", "Add Exam Week"), systemImage: "plus.circle")
                }
                .disabled(!canAddExamWeek)
            } footer: {
                examWeekFooter
            }

            Section {
                if sortedExamWeeks.isEmpty {
                    ContentUnavailableView(
                        text.localized("暂无考试周", "No Exam Weeks"),
                        systemImage: "calendar.badge.clock",
                        description: Text(text.localized("可以添加多个考试周，例如期中、期末或不同校区的考试安排。", "Add multiple exam weeks, such as midterms, finals, or campus-specific exam periods."))
                    )
                } else {
                    ForEach(Array(sortedExamWeeks.enumerated()), id: \.element.id) { index, week in
                        examWeekRow(week, fallbackIndex: index + 1)
                    }
                    .onDelete(perform: deleteExamWeeks)
                }
            } header: {
                Text(text.localized("已添加考试周", "Added Exam Weeks"))
            }
        }
        .navigationTitle(text.localized("考试周", "Exam Weeks"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !sortedExamWeeks.isEmpty {
                EditButton()
            }
        }
    }

    @ViewBuilder
    private var examWeekFooter: some View {
        if exactDuplicateExists {
            Text(text.localized("这个考试周范围已经添加过。", "This exam week range has already been added."))
        } else if let overlappingWeek {
            Text(text.localized("这个范围与“\(displayTitle(for: overlappingWeek, fallbackIndex: nil))”重叠，请调整日期。", "This range overlaps with \"\(displayTitle(for: overlappingWeek, fallbackIndex: nil))\". Adjust the dates."))
        } else {
            Text(text.localized("可添加多个不重叠的考试周。留空名称时会自动命名。", "You can add multiple non-overlapping exam weeks. Empty names are filled automatically."))
        }
    }

    private func examWeekRow(_ week: ExamWeekRange, fallbackIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayTitle(for: week, fallbackIndex: fallbackIndex))
                    Text("\(text.shortDate(week.startsOn)) - \(text.shortDate(week.endsOn))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "calendar.badge.clock")
            }

            Toggle(text.localized("课表显示课程", "Show Courses in Timetable"), isOn: examWeekShowsCoursesBinding(for: week))
                .font(.caption)
        }
    }

    private func examWeekShowsCoursesBinding(for week: ExamWeekRange) -> Binding<Bool> {
        Binding {
            appSettings.examWeeks.first { $0.id == week.id }?.showsCourses ?? true
        } set: { newValue in
            guard let index = appSettings.examWeeks.firstIndex(where: { $0.id == week.id }) else { return }
            appSettings.examWeeks[index].showsCourses = newValue
        }
    }

    private func addExamWeek() {
        guard canAddExamWeek else { return }

        appSettings.examWeeks.append(
            ExamWeekRange(
                title: proposedTitle,
                startsOn: normalizedStartsOn,
                endsOn: normalizedEndsOn,
                showsCourses: showsCourses
            )
        )
        title = ""
        showsCourses = true
        startsOn = Calendar.current.date(byAdding: .day, value: 1, to: normalizedEndsOn) ?? Date()
        endsOn = Calendar.current.date(byAdding: .day, value: 7, to: startsOn) ?? startsOn
    }

    private func deleteExamWeeks(_ offsets: IndexSet) {
        let ids = offsets.map { sortedExamWeeks[$0].id }
        appSettings.examWeeks.removeAll { ids.contains($0.id) }
    }

    private func displayTitle(for week: ExamWeekRange, fallbackIndex: Int?) -> String {
        if let title = week.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        if let fallbackIndex {
            return text.localized("考试周 \(fallbackIndex)", "Exam Week \(fallbackIndex)")
        }
        return text.localized("考试周", "Exam Week")
    }
}

@MainActor
private struct CourseRow: View {
    @EnvironmentObject private var appSettings: AppSettings
    let course: Course
    let onVisibilityChanged: (Bool) -> Void
    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color(hex: course.colorHex))
                .frame(width: 14, height: 14)

            VStack(alignment: .leading, spacing: 4) {
                Text(course.name)
                    .font(.headline)
                Text(locationSummary.isEmpty ? appSettings.text.noLocationText : locationSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let durationText {
                    Text(durationText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                onVisibilityChanged(!course.isVisibleInSchedule)
            } label: {
                Image(systemName: course.isVisibleInSchedule ? "eye" : "eye.slash")
                    .foregroundStyle(course.isVisibleInSchedule ? Color.accentColor : .secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(appSettings.text.showCourseToggle)
            .accessibilityValue(course.isVisibleInSchedule ? appSettings.text.localized("显示", "Visible") : appSettings.text.localized("隐藏", "Hidden"))
        }
        .padding(.vertical, 4)
    }

    private var durationText: String? {
        guard let startsOn = course.startsOn, let endsOn = course.endsOn else { return nil }
        return appSettings.text.dateRange(startsOn, endsOn)
    }

    private var locationSummary: String {
        let locations = course.occurrences
            .map { $0.location.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let uniqueLocations = locations.reduce(into: [String]()) { result, location in
            if !result.contains(location) {
                result.append(location)
            }
        }

        if uniqueLocations.isEmpty {
            return course.location.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return uniqueLocations.joined(separator: " / ")
    }
}

private struct ReplacementClassRow: View {
    @EnvironmentObject private var appSettings: AppSettings
    let replacementClass: ReplacementClass
    let course: Course?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: replacementClass.kind == .extra ? "plus.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(replacementClass.kind == .extra ? .green : .red)
                .font(.title3)

            VStack(alignment: .leading, spacing: 4) {
                Text("\(replacementClass.kind.title(language: appSettings.language)) · \(course?.name ?? appSettings.text.deletedCourseText)")
                    .font(.headline)
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    private var detailText: String {
        let date = appSettings.text.abbreviatedDateTime(replacementClass.startsAt)
        if replacementClass.kind == .extra, !replacementClass.location.isEmpty {
            return "\(date) · \(replacementClass.location)"
        }
        return date
    }
}

struct ReplacementClassEditorView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var appSettings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ReplacementClassDraft
    @State private var originalDraft: ReplacementClassDraft
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false

    private let courses: [Course]
    private let semester: Semester?
    private let onSave: (ReplacementClass) -> Void
    private let onDelete: (() -> Void)?
    private let isPresentedModally: Bool
    private let draftPersistenceKey: String

    init(
        replacementClass: ReplacementClass?,
        semester: Semester?,
        courses: [Course],
        isPresentedModally: Bool = true,
        onSave: @escaping (ReplacementClass) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.courses = courses
        self.semester = semester
        self.onSave = onSave
        self.onDelete = onDelete
        self.isPresentedModally = isPresentedModally
        let draftPersistenceKey = Self.persistenceKey(replacementClass: replacementClass, semesterID: replacementClass?.semesterID ?? semester?.id)
        var baseDraft = ReplacementClassDraft(
            replacementClass: replacementClass,
            semesterID: replacementClass?.semesterID ?? semester?.id ?? UUID(),
            courses: courses
        )
        let baseSelectedCourse = courses.first { $0.id == baseDraft.courseID } ?? courses.first
        baseDraft.selectDefaultOccurrence(from: baseSelectedCourse)
        baseDraft.alignDate(selectedCourse: baseSelectedCourse, semester: semester)
        baseDraft.selectDefaultLocation(from: baseSelectedCourse)
        let initialDraft = DraftPersistence.load(ReplacementClassDraft.self, for: draftPersistenceKey) ?? baseDraft
        _draft = State(initialValue: initialDraft)
        _originalDraft = State(initialValue: baseDraft)
        self.draftPersistenceKey = draftPersistenceKey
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

    private var editorContent: some View {
        Form {
            Section(text.replacementTypeSection) {
                Picker(text.replacementTypePicker, selection: $draft.kind) {
                    ForEach(ReplacementClassKind.allCases) { kind in
                        Text(kind.title(language: appSettings.language)).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: draft.kind) { _, _ in
                    draft.alignDate(selectedCourse: selectedCourse, semester: semester)
                }
            }

            Section(text.coursesSection) {
                Picker(text.coursePickerTitle, selection: $draft.courseID) {
                    ForEach(courses) { course in
                        Text(course.name).tag(course.id)
                    }
                }
                .onChange(of: draft.courseID) { _, _ in
                    draft.selectDefaultOccurrence(from: selectedCourse)
                    draft.alignDate(selectedCourse: selectedCourse, semester: semester)
                    draft.selectDefaultLocation(from: selectedCourse)
                }
            }

            if draft.kind == .extra {
                Section {
                    DatePicker(text.classTimePickerTitle, selection: $draft.startsAt, displayedComponents: [.date, .hourAndMinute])

                    Stepper(value: $draft.durationMinutes, in: 30...240, step: 15) {
                        Text(text.durationMinutes(draft.durationMinutes))
                    }

                    if let selectedCourse, !selectedCourse.availableLocations.isEmpty {
                        Picker(text.locationPlaceholder, selection: $draft.location) {
                            ForEach(selectedCourse.availableLocations, id: \.self) { location in
                                Text(location).tag(location)
                            }
                            Text(text.localized("自定义地点", "Custom Location")).tag("")
                        }
                    }

                    TextField(text.localized("地点（可选择或自行输入）", "Location (choose or enter)"), text: $draft.location)
                } header: {
                    Text(text.extraClassBadge)
                } footer: {
                    Text(text.extraClassFooter)
                }
            } else {
                Section(text.cancellationSection) {
                    if let selectedCourse, selectedCourse.occurrences.isEmpty {
                        Text(text.noRegularTimes)
                            .foregroundStyle(.secondary)
                    } else if let selectedCourse {
                        Picker(text.originalClassTimePicker, selection: $draft.occurrenceID) {
                            ForEach(selectedCourse.occurrences) { occurrence in
                                Text(occurrenceTitle(occurrence))
                                    .tag(Optional(occurrence.id))
                            }
                        }
                        .onChange(of: draft.occurrenceID) { _, _ in
                            draft.alignDate(selectedCourse: selectedCourse, semester: semester)
                        }

                        if let occurrence = selectedOccurrence {
                            CancellationDateCalendar(
                                selection: $draft.startsAt,
                                occurrence: occurrence,
                                course: selectedCourse,
                                semester: semester
                            )
                            .environmentObject(appSettings)
                        }
                    }
                }
            }

            if !draft.isNewReplacementClass, onDelete != nil {
                Section {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label(text.deleteReplacementClassLabel, systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle(draft.isNewReplacementClass ? text.newReplacementClassTitle : text.editReplacementClassTitle)
        .alert(text.deleteReplacementClassAlertTitle, isPresented: $isConfirmingDelete) {
            Button(text.deleteButton, role: .destructive) {
                onDelete?()
                guard !store.saveFailed else { return }
                DraftPersistence.clear(draftPersistenceKey)
                dismiss()
            }
            Button(text.cancelButton, role: .cancel) {}
        } message: {
            Text(text.deleteReplacementClassMessage)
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
                    if let replacementClass = draft.makeReplacementClass(selectedCourse: selectedCourse, semester: semester) {
                        onSave(replacementClass)
                        guard !store.saveFailed else { return }
                        originalDraft = draft
                        DraftPersistence.clear(draftPersistenceKey)
                        dismiss()
                    }
                }
                .disabled(!draft.canSave(selectedCourse: selectedCourse, semester: semester))
            }
        }
        .onAppear {
            draft.selectDefaultOccurrence(from: selectedCourse)
            draft.alignDate(selectedCourse: selectedCourse, semester: semester)
            draft.selectDefaultLocation(from: selectedCourse)
        }
        .onChange(of: draft) { _, newValue in
            DraftPersistence.save(newValue, for: draftPersistenceKey)
        }
    }

    private var selectedCourse: Course? {
        courses.first { $0.id == draft.courseID } ?? courses.first
    }

    private var selectedOccurrence: CourseOccurrence? {
        selectedCourse?.occurrences.first { $0.id == draft.occurrenceID }
    }

    private func occurrenceTitle(_ occurrence: CourseOccurrence) -> String {
        let hour = String(format: "%02d", occurrence.startHour)
        let minute = String(format: "%02d", occurrence.startMinute)
        return text.occurrenceTitle(weekday: occurrence.weekday, time: "\(hour):\(minute)", durationMinutes: occurrence.durationMinutes)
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

    private static func persistenceKey(replacementClass: ReplacementClass?, semesterID: Semester.ID?) -> String {
        if let replacementClass {
            return "replacement.\(replacementClass.id.uuidString)"
        }
        return "replacement.new.\(semesterID?.uuidString ?? "unknown")"
    }
}

private struct CancellationDateCalendar: View {
    @EnvironmentObject private var appSettings: AppSettings
    @Binding var selection: Date
    let occurrence: CourseOccurrence
    let course: Course?
    let semester: Semester?

    @State private var displayedMonth: Date

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    init(selection: Binding<Date>, occurrence: CourseOccurrence, course: Course?, semester: Semester?) {
        _selection = selection
        self.occurrence = occurrence
        self.course = course
        self.semester = semester
        _displayedMonth = State(initialValue: Self.monthStart(for: selection.wrappedValue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    changeMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(appSettings.text.previousMonthAccessibility)

                Spacer()

                Text(appSettings.text.monthTitle(displayedMonth))
                    .font(.headline)

                Spacer()

                Button {
                    changeMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(appSettings.text.nextMonthAccessibility)
            }

            HStack {
                ForEach(Weekday.allCases) { weekday in
                    Text(weekday.shortTitle(language: appSettings.language))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(monthDays.enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayButton(day)
                    } else {
                        Color.clear
                            .frame(height: 34)
                    }
                }
            }

            Text(appSettings.text.validCancellationDatesHint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .onAppear(perform: alignSelection)
        .onChange(of: selection) { _, newValue in
            if !Calendar.current.isDate(newValue, equalTo: displayedMonth, toGranularity: .month) {
                displayedMonth = Self.monthStart(for: newValue)
            }
        }
        .onChange(of: occurrence.id) { _, _ in
            alignSelection()
        }
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = Weekday.monday.rawValue
        return calendar
    }

    private var monthDays: [Date?] {
        let monthStart = Self.monthStart(for: displayedMonth, calendar: calendar)
        guard let dayRange = calendar.range(of: .day, in: .month, for: monthStart) else { return [] }

        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingEmptyDays = (firstWeekday - calendar.firstWeekday + 7) % 7
        let days = dayRange.compactMap { day in
            calendar.date(byAdding: .day, value: day - 1, to: monthStart)
        }

        return Array(repeating: nil, count: leadingEmptyDays) + days
    }

    private func dayButton(_ date: Date) -> some View {
        let isEnabled = date.isClassDate(for: occurrence, course: course, semester: semester)
        let isSelected = calendar.isDate(date, inSameDayAs: selection)

        return Button {
            selection = date
        } label: {
            Text(date, format: .dateTime.day())
                .font(.subheadline.weight(isSelected ? .bold : .regular))
                .foregroundStyle(foregroundStyle(isEnabled: isEnabled, isSelected: isSelected))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background {
                    if isSelected {
                        Circle()
                            .fill(Color.accentColor)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(appSettings.text.longDate(date))
    }

    private func foregroundStyle(isEnabled: Bool, isSelected: Bool) -> Color {
        if isSelected {
            return .white
        }
        return isEnabled ? .primary : .secondary.opacity(0.35)
    }

    private func changeMonth(by value: Int) {
        displayedMonth = calendar.date(byAdding: .month, value: value, to: displayedMonth) ?? displayedMonth
    }

    private func alignSelection() {
        guard !selection.isClassDate(for: occurrence, course: course, semester: semester),
              let nextDate = selection.nextClassDate(for: occurrence, course: course, semester: semester)
        else { return }

        selection = nextDate
        displayedMonth = Self.monthStart(for: nextDate, calendar: calendar)
    }

    private static func monthStart(for date: Date, calendar: Calendar = .current) -> Date {
        var calendar = calendar
        calendar.firstWeekday = Weekday.monday.rawValue
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }
}

private struct ReplacementClassDraft: Codable, Equatable {
    var id: ReplacementClass.ID
    var semesterID: Semester.ID
    var courseID: Course.ID
    var kind: ReplacementClassKind
    var occurrenceID: CourseOccurrence.ID?
    var startsAt: Date
    var durationMinutes: Int
    var location: String
    var isNewReplacementClass: Bool

    init(replacementClass: ReplacementClass?, semesterID: Semester.ID, courses: [Course]) {
        let defaultCourse = courses.first
        let defaultOccurrence = defaultCourse?.occurrences.first

        self.id = replacementClass?.id ?? UUID()
        self.semesterID = replacementClass?.semesterID ?? semesterID
        self.courseID = replacementClass?.courseID ?? defaultCourse?.id ?? UUID()
        self.kind = replacementClass?.kind ?? .extra
        self.occurrenceID = replacementClass?.occurrenceID ?? defaultOccurrence?.id
        self.startsAt = replacementClass?.startsAt ?? Date()
        self.durationMinutes = replacementClass?.durationMinutes ?? defaultOccurrence?.durationMinutes ?? 90
        self.location = replacementClass?.location ?? ""
        self.isNewReplacementClass = replacementClass == nil
    }

    mutating func selectDefaultOccurrence(from course: Course?) {
        guard let course else { return }
        if occurrenceID == nil || !course.occurrences.contains(where: { $0.id == occurrenceID }) {
            occurrenceID = course.occurrences.first?.id
        }
    }

    mutating func selectDefaultLocation(from course: Course?) {
        guard kind == .extra,
              location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let location = course?.availableLocations.first
        else { return }

        self.location = location
    }

    mutating func alignDate(selectedCourse: Course?, semester: Semester?) {
        guard let selectedCourse else { return }

        if kind == .extra {
            guard !startsAt.isInsideScheduleWindow(for: selectedCourse, semester: semester),
                  let nextDate = startsAt.nextScheduleDate(for: selectedCourse, semester: semester)
            else { return }

            startsAt = nextDate
            return
        }

        guard let occurrence = selectedCourse.occurrences.first(where: { $0.id == occurrenceID }) else { return }

        durationMinutes = occurrence.durationMinutes
        guard !startsAt.isClassDate(for: occurrence, course: selectedCourse, semester: semester) else { return }
        startsAt = startsAt.nextClassDate(for: occurrence, course: selectedCourse, semester: semester) ?? startsAt
    }

    func canSave(selectedCourse: Course?, semester: Semester?) -> Bool {
        guard let selectedCourse else { return false }
        if kind == .cancellation {
            guard let occurrence = selectedCourse.occurrences.first(where: { $0.id == occurrenceID }) else { return false }
            return startsAt.isClassDate(for: occurrence, course: selectedCourse, semester: semester)
        }
        return startsAt.isInsideScheduleWindow(for: selectedCourse, semester: semester)
    }

    func makeReplacementClass(selectedCourse: Course?, semester: Semester?) -> ReplacementClass? {
        guard let selectedCourse else { return nil }

        switch kind {
        case .extra:
            guard startsAt.isInsideScheduleWindow(for: selectedCourse, semester: semester) else { return nil }

            return ReplacementClass(
                id: id,
                semesterID: semesterID,
                courseID: selectedCourse.id,
                kind: kind,
                startsAt: startsAt,
                durationMinutes: durationMinutes,
                location: location.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        case .cancellation:
            guard let occurrence = selectedCourse.occurrences.first(where: { $0.id == occurrenceID }),
                  startsAt.isClassDate(for: occurrence, course: selectedCourse, semester: semester),
                  let cancellationStart = startsAt.withTime(hour: occurrence.startHour, minute: occurrence.startMinute)
            else { return nil }

            return ReplacementClass(
                id: id,
                semesterID: semesterID,
                courseID: selectedCourse.id,
                kind: kind,
                occurrenceID: occurrence.id,
                startsAt: cancellationStart,
                durationMinutes: occurrence.durationMinutes
            )
        }
    }
}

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

private struct SemesterDraft: Codable, Equatable {
    var id: Semester.ID
    var title: String
    var startsOn: Date
    var endsOn: Date
    var isActive: Bool
    var wasActive: Bool
    var isNewSemester: Bool

    init(semester: Semester?) {
        self.id = semester?.id ?? UUID()
        self.title = semester?.title ?? ""
        self.startsOn = semester?.startsOn ?? Date()
        self.endsOn = semester?.endsOn ?? Calendar.current.date(byAdding: .month, value: 4, to: Date()) ?? Date()
        self.isActive = semester?.isActive ?? false
        self.wasActive = semester?.isActive ?? false
        self.isNewSemester = semester == nil
    }

    var canSave: Bool {
        Calendar.current.compare(startsOn, to: endsOn, toGranularity: .day) != .orderedDescending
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
            isActive: isActive || wasActive
        )
    }
}

private extension Course {
    var availableLocations: [String] {
        let locations = occurrences
            .map { $0.location.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            + [location.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }

        return locations.reduce(into: [String]()) { result, location in
            if !result.contains(location) {
                result.append(location)
            }
        }
    }
}

private extension Date {
    func withTime(hour: Int, minute: Int) -> Date? {
        var calendar = Calendar.current
        calendar.timeZone = .current
        var components = calendar.dateComponents([.year, .month, .day], from: self)
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)
    }

    func isInsideScheduleWindow(for course: Course, semester: Semester?) -> Bool {
        let lowerBound = [semester?.startsOn, course.startsOn]
            .compactMap { $0 }
            .max()
        let upperBound = [semester?.endsOn, course.endsOn]
            .compactMap { $0 }
            .min()

        if let lowerBound, Calendar.current.compare(self, to: lowerBound, toGranularity: .day) == .orderedAscending {
            return false
        }
        if let upperBound, Calendar.current.compare(self, to: upperBound, toGranularity: .day) == .orderedDescending {
            return false
        }
        return true
    }

    func nextScheduleDate(for course: Course, semester: Semester?) -> Date? {
        let lowerBound = [semester?.startsOn, course.startsOn]
            .compactMap { $0 }
            .max()
        let upperBound = [semester?.endsOn, course.endsOn]
            .compactMap { $0 }
            .min()

        let candidate = lowerBound.map { max(self, $0) } ?? self
        if let upperBound, Calendar.current.compare(candidate, to: upperBound, toGranularity: .day) == .orderedDescending {
            return nil
        }
        return candidate
    }

    func isClassDate(for occurrence: CourseOccurrence, course: Course?, semester: Semester?) -> Bool {
        var calendar = Calendar.current
        calendar.firstWeekday = Weekday.monday.rawValue
        guard calendar.component(.weekday, from: self) == occurrence.weekday.rawValue,
              let classStart = withTime(hour: occurrence.startHour, minute: occurrence.startMinute)
        else { return false }

        if let course, !classStart.isInsideScheduleWindow(for: course, semester: semester) { return false }

        if occurrence.weekPattern != .everyWeek {
            guard let semester,
                  let weekNumber = CourseSchedule.weekNumber(for: self, semester: semester, calendar: calendar),
                  CourseSchedule.occursInWeek(weekNumber, occurrence: occurrence)
            else { return false }
        }

        return true
    }

    func nextClassDate(for occurrence: CourseOccurrence, course: Course?, semester: Semester?) -> Date? {
        var calendar = Calendar.current
        calendar.firstWeekday = Weekday.monday.rawValue

        let effectiveStart = [semester?.startsOn, course?.startsOn]
            .compactMap { $0 }
            .max()
        let start = effectiveStart.map { max(calendar.startOfDay(for: self), calendar.startOfDay(for: $0)) }
            ?? calendar.startOfDay(for: self)
        let searchLimit = [semester?.endsOn, course?.endsOn]
            .compactMap { $0 }
            .min()
            ?? calendar.date(byAdding: .year, value: 1, to: start)
            ?? start.addingTimeInterval(365 * 24 * 60 * 60)

        var cursor = start
        while cursor <= searchLimit {
            if cursor.isClassDate(for: occurrence, course: course, semester: semester) {
                return cursor
            }

            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) else { return nil }
            cursor = nextDay
        }

        return nil
    }
}
