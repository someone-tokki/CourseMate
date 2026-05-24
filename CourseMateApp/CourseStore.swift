import Foundation
import SharedCourseKit
import WidgetKit

@MainActor
final class CourseStore: ObservableObject {
    @Published private(set) var catalog: CourseCatalog
    @Published var selectedSemesterID: Semester.ID?

    private let appGroupIdentifier: String
    private let syncController: CourseCatalogSyncController?

    init(
        appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier,
        syncController: CourseCatalogSyncController? = nil
    ) {
        self.appGroupIdentifier = appGroupIdentifier
        self.syncController = syncController
        let catalog = CourseStorage.loadCatalog(appGroupIdentifier: appGroupIdentifier)
        self.catalog = catalog
        self.selectedSemesterID = catalog.activeSemester?.id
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
        catalog.semesters = catalog.semesters.map { current in
            var copy = current
            copy.isActive = current.id == semester.id
            return copy
        }
        selectedSemesterID = semester.id
        persist()
    }

    func addSemester(title: String, startsOn: Date, endsOn: Date, isActive: Bool = false) {
        let shouldActivate = catalog.semesters.isEmpty || isActive
        let semester = Semester(title: title, startsOn: startsOn, endsOn: endsOn, isActive: shouldActivate)
        catalog.semesters.append(semester)
        selectedSemesterID = semester.id
        if shouldActivate {
            setActiveSemester(semester)
        } else {
            persist()
        }
    }

    func updateSemester(_ semester: Semester) {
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

        persist()
    }

    func deleteSemester(_ semester: Semester) {
        let wasActive = semester.isActive
        catalog.semesters.removeAll { $0.id == semester.id }
        catalog.courses.removeAll { $0.semesterID == semester.id }
        catalog.replacementClasses.removeAll { $0.semesterID == semester.id }
        catalog.events.removeAll { $0.semesterID == semester.id }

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

        persist()
    }

    func upsertCourse(_ course: Course) {
        if let index = catalog.courses.firstIndex(where: { $0.id == course.id }) {
            catalog.courses[index] = course
        } else {
            catalog.courses.append(course)
        }
        persist()
    }

    func importCourses(_ courses: [Course]) {
        guard !courses.isEmpty else { return }
        for course in courses {
            if let index = catalog.courses.firstIndex(where: { $0.id == course.id }) {
                catalog.courses[index] = course
            } else {
                catalog.courses.append(course)
            }
        }
        persist()
    }

    func deleteCourse(_ course: Course) {
        catalog.courses.removeAll { $0.id == course.id }
        catalog.replacementClasses.removeAll { $0.courseID == course.id }
        catalog.events.removeAll { $0.courseID == course.id }
        persist()
    }

    func toggleCourseVisibility(_ course: Course, isVisible: Bool) {
        guard let index = catalog.courses.firstIndex(where: { $0.id == course.id }) else { return }
        catalog.courses[index].isVisibleInSchedule = isVisible
        persist()
    }

    func upsertReplacementClass(_ replacementClass: ReplacementClass) {
        if let index = catalog.replacementClasses.firstIndex(where: { $0.id == replacementClass.id }) {
            catalog.replacementClasses[index] = replacementClass
        } else {
            catalog.replacementClasses.append(replacementClass)
        }
        persist()
    }

    func deleteReplacementClass(_ replacementClass: ReplacementClass) {
        catalog.replacementClasses.removeAll { $0.id == replacementClass.id }
        persist()
    }

    func upsertEventCategory(_ category: EventCategory) {
        if let index = catalog.eventCategories.firstIndex(where: { $0.id == category.id }) {
            catalog.eventCategories[index] = category
        } else {
            catalog.eventCategories.append(category)
        }
        persist()
    }

    func deleteEventCategory(_ category: EventCategory) {
        catalog.eventCategories.removeAll { $0.id == category.id }
        catalog.events.removeAll { $0.categoryID == category.id }
        persist()
    }

    func upsertEvent(_ event: CourseEvent) {
        if let index = catalog.events.firstIndex(where: { $0.id == event.id }) {
            catalog.events[index] = event
        } else {
            catalog.events.append(event)
        }
        persist()
    }

    func setEventCompleted(_ event: CourseEvent, isCompleted: Bool) {
        guard let index = catalog.events.firstIndex(where: { $0.id == event.id }) else { return }
        catalog.events[index].isCompleted = isCompleted
        persist()
    }

    func deleteEvent(_ event: CourseEvent) {
        catalog.events.removeAll { $0.id == event.id }
        persist()
    }

    func syncToWatch() {
        syncController?.send(catalog)
    }

    private func persist() {
        do {
            try CourseStorage.saveCatalog(catalog, appGroupIdentifier: appGroupIdentifier)
            WidgetCenter.shared.reloadAllTimelines()
            syncController?.send(catalog)
        } catch {
            assertionFailure("Failed to save course catalog: \(error)")
        }
    }
}
