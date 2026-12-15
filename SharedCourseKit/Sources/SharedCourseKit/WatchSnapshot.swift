import Foundation

/// Keep the original catalog key so that either device may be updated first.
public struct WatchSnapshot: Sendable {
    public static let revisionKey = "courseCatalogRevision"
    public static let acknowledgementKey = "courseCatalogReceived"
    public let data: Data
    public let revision: Int
    public let policy: NextItemDisplayPolicy

    public init(data: Data, revision: Int, policy: NextItemDisplayPolicy) {
        self.data = data
        self.revision = revision
        self.policy = policy
    }

    public init?(message: [String: Any]) {
        guard let data = message[CourseStorage.catalogTransferDataKey] as? Data else { return nil }
        self.data = data
        self.revision = message[Self.revisionKey] as? Int ?? 0
        self.policy = NextItemDisplayPolicy(
            durationProgressPercentage: message[NextItemDisplayPolicy.durationProgressPercentageKey] as? Int ?? NextItemDisplayPolicy.defaultDurationProgressPercentage,
            pointEventGraceMinutes: message[NextItemDisplayPolicy.pointEventGraceMinutesKey] as? Int ?? NextItemDisplayPolicy.defaultPointEventGraceMinutes,
            onlyShowsToday: message[NextItemDisplayPolicy.onlyShowsTodayKey] as? Bool ?? NextItemDisplayPolicy.defaultOnlyShowsToday
        )
    }

    public var message: [String: Any] {
        [CourseStorage.catalogTransferDataKey: data, Self.revisionKey: revision,
         NextItemDisplayPolicy.durationProgressPercentageKey: policy.durationProgressPercentage,
         NextItemDisplayPolicy.pointEventGraceMinutesKey: policy.pointEventGraceMinutes,
         NextItemDisplayPolicy.onlyShowsTodayKey: policy.onlyShowsToday]
    }

    public func shouldAccept(after last: Int) -> Bool {
        revision > last || (revision == 0 && last == 0)
    }
}
