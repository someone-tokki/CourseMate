import Foundation

/// Keep the original catalog key so that either device may be updated first.
public struct WatchSnapshot: Sendable {
    public static let revisionKey = "courseCatalogRevision"
    public static let acknowledgementKey = "courseCatalogReceived"
    public let data: Data
    public let revision: Int
    public let policy: NextItemDisplayPolicy
    public let language: AppLanguage

    public init(data: Data, revision: Int, policy: NextItemDisplayPolicy, language: AppLanguage = .simplifiedChinese) {
        self.data = data
        self.revision = revision
        self.policy = policy
        self.language = language
    }

    public init(catalog: CourseCatalog, currentSemesterOnly: Bool, showsEvents: Bool,
                revision: Int, policy: NextItemDisplayPolicy, language: AppLanguage) throws {
        var copy = catalog
        if currentSemesterOnly, let term = catalog.activeSemester {
            copy.semesters = [term]
            copy.courses.removeAll { $0.semesterID != term.id }
            let courseIDs = Set(copy.courses.map(\.id))
            copy.replacementClasses.removeAll { $0.semesterID != term.id || !courseIDs.contains($0.courseID) }
            copy.events.removeAll { $0.semesterID != nil && $0.semesterID != term.id }
            for i in copy.events.indices {
                if let id = copy.events[i].courseID, !courseIDs.contains(id) { copy.events[i].courseID = nil }
            }
        }
        copy.eventCategories.removeAll { !showsEvents || !$0.isVisibleOnWatch }
        let categoryIDs = Set(copy.eventCategories.map(\.id))
        copy.events.removeAll { $0.isCompleted || !categoryIDs.contains($0.categoryID) }
        for i in copy.events.indices { copy.events[i].notes = "" }

        let encoder = JSONEncoder.courseMate
        encoder.outputFormatting = []
        self.init(data: try encoder.encode(copy), revision: revision, policy: policy, language: language)
    }

    public init?(message: [String: Any]) {
        guard let data = message[CourseStorage.catalogTransferDataKey] as? Data else { return nil }
        self.data = data
        self.revision = message[Self.revisionKey] as? Int ?? 0
        self.language = (message[AppLanguage.key] as? String).flatMap(AppLanguage.init(rawValue:)) ?? .simplifiedChinese
        self.policy = NextItemDisplayPolicy(
            durationProgressPercentage: message[NextItemDisplayPolicy.durationProgressPercentageKey] as? Int ?? NextItemDisplayPolicy.defaultDurationProgressPercentage,
            pointEventGraceMinutes: message[NextItemDisplayPolicy.pointEventGraceMinutesKey] as? Int ?? NextItemDisplayPolicy.defaultPointEventGraceMinutes,
            onlyShowsToday: message[NextItemDisplayPolicy.onlyShowsTodayKey] as? Bool ?? NextItemDisplayPolicy.defaultOnlyShowsToday
        )
    }

    public var metadata: [String: Any] {
        [Self.revisionKey: revision, AppLanguage.key: language.rawValue,
         NextItemDisplayPolicy.durationProgressPercentageKey: policy.durationProgressPercentage,
         NextItemDisplayPolicy.pointEventGraceMinutesKey: policy.pointEventGraceMinutes,
         NextItemDisplayPolicy.onlyShowsTodayKey: policy.onlyShowsToday]
    }

    public var message: [String: Any] {
        var message = metadata
        message[CourseStorage.catalogTransferDataKey] = data
        return message
    }

    public func shouldAccept(after last: Int) -> Bool {
        revision > last || (revision == 0 && last == 0)
    }
}
