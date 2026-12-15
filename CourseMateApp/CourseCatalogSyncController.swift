import Combine
import Foundation
import SharedCourseKit
import WatchConnectivity

final class CourseCatalogSyncController: NSObject, ObservableObject, @unchecked Sendable {
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var debugStatus = "Not started"

    private let session: WCSession?
    private let appGroupIdentifier: String
    // WCSession may request a reply off the main thread.
    private let lock = NSLock()
    private var snapshot: WatchSnapshot?
    private var latest: WatchSnapshot? { lock.withLock { snapshot } }
    private static let watchSyncScopeKey = "settings.watch.syncScope"
    private static let globallyShowsEventsOnWatchKey = "settings.events.globalWatch"

    init(appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) {
        self.appGroupIdentifier = appGroupIdentifier
        self.session = WCSession.isSupported() ? .default : nil
        super.init()
    }

    @MainActor func start(with catalog: CourseCatalog) {
        guard let session else { debugStatus = "Watch unavailable"; return }
        session.delegate = self
        send(catalog)
        if session.activationState != .activated { session.activate() }
    }

    @MainActor func send(_ catalog: CourseCatalog) {
        guard let session else { return }
        do {
            let shared = try CourseStorage.sharedDefaults(appGroupIdentifier)
            let previous = shared.integer(forKey: WatchSnapshot.revisionKey)
            let revision = max(previous + 1, Int(Date().timeIntervalSince1970 * 1000))
            let next = WatchSnapshot(
                data: try CourseStorage.encodedCatalogData(catalogForCurrentSettings(catalog)),
                revision: revision, policy: NextItemDisplayPolicy.load(appGroupIdentifier: appGroupIdentifier)
            )
            shared.set(revision, forKey: WatchSnapshot.revisionKey)
            lock.withLock { snapshot = next }
            deliverLatest(using: session)
        } catch {
            debugStatus = error.localizedDescription
        }
    }

    @MainActor private func deliverLatest(using session: WCSession) {
        guard let latest else { return }
        guard session.activationState == .activated else { debugStatus = "Waiting for activation"; return }
        guard session.isPaired else { debugStatus = "Apple Watch is not paired"; return }
        guard session.isWatchAppInstalled else { debugStatus = "Watch app is not installed"; return }
        do {
            // Application context replaces pending updates. Avoid queuing every intermediate edit.
            try session.updateApplicationContext(latest.message)
            debugStatus = "Waiting for Watch confirmation"
        } catch {
            debugStatus = error.localizedDescription
        }
    }

    private func catalogForCurrentSettings(_ catalog: CourseCatalog) -> CourseCatalog {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        let syncScope = defaults.string(forKey: Self.watchSyncScopeKey) ?? "currentSemester"
        let showsEventsOnWatch = defaults.object(forKey: Self.globallyShowsEventsOnWatchKey) as? Bool ?? true

        var filteredCatalog = catalog
        if syncScope == "currentSemester", let activeSemester = catalog.activeSemester {
            filteredCatalog.semesters = [activeSemester]
            filteredCatalog.courses = catalog.courses.filter { $0.semesterID == activeSemester.id }
            let courseIDs = Set(filteredCatalog.courses.map(\.id))
            filteredCatalog.replacementClasses = catalog.replacementClasses.filter {
                $0.semesterID == activeSemester.id && courseIDs.contains($0.courseID)
            }
            filteredCatalog.events = catalog.events.filter {
                $0.semesterID == nil || $0.semesterID == activeSemester.id
            }
        }

        if !showsEventsOnWatch {
            filteredCatalog.eventCategories = filteredCatalog.eventCategories.map { category in
                var copy = category
                copy.isVisibleOnWatch = false
                return copy
            }
        }

        return filteredCatalog
    }

}

extension CourseCatalogSyncController: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let message = error?.localizedDescription
        Task { @MainActor in
            if let message { self.debugStatus = message }
            else if let active = self.session { self.deliverLatest(using: active) }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            if let active = self.session { self.deliverLatest(using: active) }
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let revision = message[WatchSnapshot.acknowledgementKey] as? Int {
            Task { @MainActor in
                guard self.latest?.revision == revision else { return }
                self.lastSyncDate = Date()
                self.debugStatus = "Synced"
            }
        } else if message["requestCatalog"] as? Bool == true, let latest {
            session.sendMessage(latest.message, replyHandler: nil, errorHandler: nil)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["requestCatalog"] as? Bool == true, let latest else { replyHandler([:]); return }
        replyHandler(latest.message)
    }
}
