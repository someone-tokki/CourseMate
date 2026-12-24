import Foundation
import SharedCourseKit
import WidgetKit
import UIKit

/// While the app is in the foreground, the system honors one reload and holds back the rest.
/// Ask again on the way out so widgets end up with the last change, not the first.
@MainActor
enum WidgetRefresh {
    private static var hasChanges = false

    static func request() {
        hasChanges = true
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func finishOnBackground() {
        guard hasChanges else { return }
        hasChanges = false
        WidgetCenter.shared.reloadAllTimelines()
    }
}

@MainActor
final class CourseStore: ObservableObject {
    enum State: Equatable { case ready, missing, inaccessible, damaged, snapshotFailed }

    @Published private(set) var state = State.inaccessible
    @Published private(set) var catalog = CourseCatalog()
    @Published private(set) var session = UUID()
    @Published var selectedSemesterID: Semester.ID?
    @Published var saveFailed = false
    enum Deletion { case course(Course), event(CourseEvent), replacement(ReplacementClass) }
    @Published var pendingDeletion: Deletion?
    @Published private(set) var undoCatalog: CourseCatalog?

    func dismissUndo() { undoCatalog = nil }

    func undoDeletion() {
        guard let undoCatalog else { return }
        persist(undoCatalog)
        if !saveFailed { selectedSemesterID = catalog.activeSemester?.id }
    }

    func semesterRemovalMessage(_ id: UUID, text: AppText) -> String {
        let courseCount = catalog.courses.filter { $0.semesterID == id }.count
        let changes = catalog.replacementClasses.filter { $0.semesterID == id }.count
        let events = catalog.events.filter { $0.semesterID == id }.count
        return text.localized("同时删除 \(courseCount) 门课程、\(changes) 条调补课和 \(events) 个事件。",
                              "Also removes \(courseCount) courses, \(changes) exceptions and \(events) events.")
    }

    func courseRemovalMessage(_ id: UUID, text: AppText) -> String {
        let changes = catalog.replacementClasses.filter { $0.courseID == id }.count
        let events = catalog.events.filter { $0.courseID == id }.count
        return text.localized("将删除 \(changes) 条调补课。默认保留 \(events) 个关联事件并解除关联。",
                              "Removes \(changes) exceptions. Keeps \(events) linked events by default and unlinks them.")
    }

    private(set) var originalBytes: Data?
    let snapshots: CatalogSnapshots
    private let appGroupIdentifier: String
    private let syncController: CourseCatalogSyncController?

    init(
        appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier,
        syncController: CourseCatalogSyncController? = nil,
        snapshots: CatalogSnapshots = CatalogSnapshots()
    ) {
        self.appGroupIdentifier = appGroupIdentifier
        self.syncController = syncController
        self.snapshots = snapshots
        reload()
    }

    func reload() {
        originalBytes = nil
        guard UIApplication.shared.isProtectedDataAvailable else { state = .inaccessible; return }
        do {
            let current = try CourseStorage.rawCatalogData(appGroupIdentifier: appGroupIdentifier)
            originalBytes = current
            try finishRestore(for: current)
            guard let bytes = current else { state = .missing; return }
            catalog = try CourseStorage.decodeCatalog(from: bytes)
            selectedSemesterID = catalog.activeSemester?.id
            do {
                try snapshots.keep(currentBackup(), in: .original)
            } catch {
                state = .snapshotFailed
                return
            }
            session = UUID()
            state = .ready
            syncToWatch()
        } catch StorageIssue.inaccessible {
            state = .inaccessible
        } catch {
            state = .damaged
        }
    }

    func currentBackup() throws -> CatalogBackup {
        guard let originalBytes else { throw StorageIssue.inaccessible }
        return CatalogBackup(data: originalBytes, preferences: try AppSettings.exportPreferences())
    }

    func createFirstSemester(_ semester: Semester) throws {
        guard state == .missing else { throw StorageIssue.changed }
        var active = semester
        active.isActive = true
        let data = try CourseStorage.encodedCatalogData(CourseCatalog(semesters: [active]))
        try restore(CatalogBackup(data: data))
    }

    private func checkOriginal() throws {
        guard UIApplication.shared.isProtectedDataAvailable,
              try CourseStorage.rawCatalogData(appGroupIdentifier: appGroupIdentifier) == originalBytes
        else { throw StorageIssue.changed }
    }

    private func finishRestore(for bytes: Data?) throws {
        try snapshots.finishRestore(for: bytes) { preferences in
            let shared = try CourseStorage.sharedDefaults(appGroupIdentifier)
            AppSettings.applyPreferences(try AppSettings.validatedPreferences(preferences), shared: shared)
        }
    }

    func restore(_ backup: CatalogBackup) throws {
        let restored = try backup.validatedCatalog()
        if let preferences = backup.preferences { _ = try AppSettings.validatedPreferences(preferences) }
        try checkOriginal()
        if originalBytes != nil {
            try snapshots.keep(currentBackup(), in: .beforeRestore)
        }
        try snapshots.keep(backup, in: .original)
        try snapshots.stageRestore(backup)
        try CourseStorage.saveCatalogData(backup.data, appGroupIdentifier: appGroupIdentifier)
        originalBytes = backup.data
        catalog = restored
        do {
            try finishRestore(for: backup.data)
        } catch {
            state = .snapshotFailed
            return
        }
        selectedSemesterID = restored.activeSemester?.id
        saveFailed = false
        undoCatalog = nil
        session = UUID()
        state = .ready
        syncToWatch()
        WidgetRefresh.request()
    }

    var selectedSemester: Semester? {
        guard let selectedSemesterID else { return catalog.activeSemester }
        return catalog.semesters.first { $0.id == selectedSemesterID } ?? catalog.activeSemester
    }

    var coursesForSelectedSemester: [Course] {
        guard let selectedSemester else { return [] }
        return catalog.courses
            .filter { $0.semesterID == selectedSemester.id }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var replacementClassesForSelectedSemester: [ReplacementClass] {
        guard let selectedSemester else { return [] }
        let now = Date()
        return catalog.replacementClasses
            .filter { $0.semesterID == selectedSemester.id }
            .filter { $0.startsAt.addingTimeInterval(TimeInterval($0.durationMinutes * 60)) > now }
            .sorted { $0.startsAt < $1.startsAt }
    }

    var eventCategories: [EventCategory] {
        catalog.eventCategories
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func events(for category: EventCategory, includeCompleted: Bool = false) -> [CourseEvent] {
        return catalog.events
            .filter { $0.categoryID == category.id }
            .filter { includeCompleted || !$0.isCompleted }
            .sorted { left, right in
                if left.isCompleted != right.isCompleted {
                    return !left.isCompleted
                }
                return left.happensAt < right.happensAt
            }
    }

    func historicalEvents(for category: EventCategory) -> [CourseEvent] {
        return catalog.events
            .filter { $0.categoryID == category.id }
            .filter(\.isCompleted)
            .sorted { $0.happensAt > $1.happensAt }
    }

    func setActiveSemester(_ semester: Semester) {
        var catalog = self.catalog
        catalog.semesters = catalog.semesters.map { current in
            var copy = current
            copy.isActive = current.id == semester.id
            return copy
        }
        selectedSemesterID = semester.id
        persist(catalog)
    }

    func addSemester(_ newSemester: Semester) {
        var catalog = self.catalog
        var semester = newSemester
        semester.isActive = catalog.semesters.isEmpty || semester.isActive
        catalog.semesters.append(semester)
        selectedSemesterID = semester.id
        if semester.isActive {
            for index in catalog.semesters.indices { catalog.semesters[index].isActive = catalog.semesters[index].id == semester.id }
        }
        persist(catalog)
    }

    func updateSemester(_ semester: Semester) {
        var catalog = self.catalog
        guard let index = catalog.semesters.firstIndex(where: { $0.id == semester.id }) else { return }
        let previousSemester = catalog.semesters[index]
        var updatedSemester = semester
        if previousSemester.isActive {
            updatedSemester.isActive = true
        }

        if updatedSemester.isActive {
            catalog.semesters = catalog.semesters.map { current in
                if current.id == updatedSemester.id {
                    return updatedSemester
                }

                var copy = current
                copy.isActive = false
                return copy
            }
        } else {
            catalog.semesters[index] = updatedSemester
        }

        selectedSemesterID = semester.id

        for courseIndex in catalog.courses.indices where catalog.courses[courseIndex].semesterID == semester.id {
            if catalog.courses[courseIndex].startsOn == previousSemester.startsOn {
                catalog.courses[courseIndex].startsOn = semester.startsOn
            }
            if catalog.courses[courseIndex].endsOn == previousSemester.endsOn {
                catalog.courses[courseIndex].endsOn = semester.endsOn
            }
        }

        persist(catalog)
    }

    func deleteSemester(_ semester: Semester) {
        var catalog = self.catalog
        let wasActive = semester.isActive
        catalog.semesters.removeAll { $0.id == semester.id }
        let removed = Set(catalog.courses.filter { $0.semesterID == semester.id }.map(\.id))
        catalog.courses.removeAll { $0.semesterID == semester.id }
        catalog.replacementClasses.removeAll { $0.semesterID == semester.id }
        catalog.events.removeAll { $0.semesterID == semester.id }
        for i in catalog.events.indices where catalog.events[i].courseID.map(removed.contains) == true {
            catalog.events[i].courseID = nil
        }

        if catalog.semesters.isEmpty {
            selectedSemesterID = nil
        } else if wasActive || !catalog.semesters.contains(where: \.isActive) {
            let activeSemesterID = catalog.semesters[0].id
            catalog.semesters = catalog.semesters.map { current in
                var copy = current
                copy.isActive = current.id == activeSemesterID
                return copy
            }
            selectedSemesterID = activeSemesterID
        } else if selectedSemesterID == semester.id {
            selectedSemesterID = catalog.activeSemester?.id
        }

        persist(catalog, canUndo: true)
    }

    func upsertCourse(_ course: Course) {
        var catalog = self.catalog
        if let index = catalog.courses.firstIndex(where: { $0.id == course.id }) {
            catalog.courses[index] = course
        } else {
            catalog.courses.append(course)
        }
        persist(catalog)
    }

    func importCourses(_ courses: [Course]) {
        var catalog = self.catalog
        guard !courses.isEmpty else { return }
        for course in courses {
            if let index = catalog.courses.firstIndex(where: { $0.id == course.id }) {
                catalog.courses[index] = course
            } else if !catalog.courses.contains(where: { $0.sameSchedule(as: course) }) {
                catalog.courses.append(course)
            }
        }
        persist(catalog)
    }

    func deleteCourse(_ course: Course, includingEvents: Bool = false) {
        var catalog = self.catalog
        catalog.courses.removeAll { $0.id == course.id }
        catalog.replacementClasses.removeAll { $0.courseID == course.id }
        if includingEvents {
            catalog.events.removeAll { $0.courseID == course.id }
        } else {
            for i in catalog.events.indices where catalog.events[i].courseID == course.id {
                catalog.events[i].courseID = nil
            }
        }
        persist(catalog, canUndo: true)
    }

    func toggleCourseVisibility(_ course: Course, isVisible: Bool) {
        var catalog = self.catalog
        guard let index = catalog.courses.firstIndex(where: { $0.id == course.id }) else { return }
        catalog.courses[index].isVisibleInSchedule = isVisible
        persist(catalog)
    }

    func upsertReplacementClass(_ replacementClass: ReplacementClass) {
        var catalog = self.catalog
        if let index = catalog.replacementClasses.firstIndex(where: { $0.id == replacementClass.id }) {
            catalog.replacementClasses[index] = replacementClass
        } else {
            catalog.replacementClasses.append(replacementClass)
        }
        persist(catalog)
    }

    func deleteReplacementClass(_ replacementClass: ReplacementClass) {
        var catalog = self.catalog
        catalog.replacementClasses.removeAll { $0.id == replacementClass.id }
        persist(catalog, canUndo: true)
    }

    func upsertEventCategory(_ category: EventCategory) {
        var catalog = self.catalog
        if let index = catalog.eventCategories.firstIndex(where: { $0.id == category.id }) {
            catalog.eventCategories[index] = category
        } else {
            catalog.eventCategories.append(category)
        }
        persist(catalog)
    }

    func deleteEventCategory(_ category: EventCategory) {
        var catalog = self.catalog
        catalog.eventCategories.removeAll { $0.id == category.id }
        catalog.events.removeAll { $0.categoryID == category.id }
        persist(catalog, canUndo: true)
    }

    func upsertEvent(_ event: CourseEvent) {
        var catalog = self.catalog
        if let index = catalog.events.firstIndex(where: { $0.id == event.id }) {
            catalog.events[index] = event
        } else {
            catalog.events.append(event)
        }
        persist(catalog)
    }

    func setEventCompleted(_ event: CourseEvent, isCompleted: Bool) {
        var catalog = self.catalog
        guard let index = catalog.events.firstIndex(where: { $0.id == event.id }) else { return }
        catalog.events[index].isCompleted = isCompleted
        persist(catalog)
    }

    func deleteEvent(_ event: CourseEvent) {
        var catalog = self.catalog
        catalog.events.removeAll { $0.id == event.id }
        persist(catalog, canUndo: true)
    }

    func syncToWatch() {
        guard state == .ready else { return }
        syncController?.send(catalog)
    }

    // Publish only after the previous value is recoverable and the write has been verified.
    private func persist(_ proposed: CourseCatalog, canUndo: Bool = false) {
        do {
            guard state == .ready else { throw StorageIssue.inaccessible }
            try checkOriginal()
            let bytes = try CourseStorage.encodedCatalogData(proposed)
            try snapshots.keep(currentBackup(), in: .previous)
            try CourseStorage.saveCatalogData(bytes, appGroupIdentifier: appGroupIdentifier)
            originalBytes = bytes
            undoCatalog = canUndo ? catalog : nil
            catalog = proposed
            saveFailed = false
            WidgetRefresh.request()
            syncToWatch()
        } catch {
            selectedSemesterID = catalog.activeSemester?.id
            saveFailed = true
        }
    }
}
