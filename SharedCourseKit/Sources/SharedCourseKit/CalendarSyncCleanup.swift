import Foundation

/// Only consider entries owned by CourseMate that were not matched to the new schedule.
public enum CalendarSyncCleanup: String, Sendable {
    case keepHistory
    case removeAll

    public func idsToRemove(unmatchedEndDates: [String: Date], now: Date) -> Set<String> {
        Set(unmatchedEndDates.compactMap { id, end in
            self == .removeAll || end > now ? id : nil
        })
    }
}
