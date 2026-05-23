import Combine
import Foundation
import SharedCourseKit
import WatchConnectivity

final class CourseCatalogSyncController: NSObject, ObservableObject, @unchecked Sendable {
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var debugStatus = "Not started"

    private let session: WCSession?
    private let appGroupIdentifier: String
    private var latestCatalog: CourseCatalog?
    private var pendingCatalog: CourseCatalog?
    private static let watchSyncScopeKey = "settings.watch.syncScope"
    private static let globallyShowsEventsOnWatchKey = "settings.events.globalWatch"

    init(appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) {
        self.appGroupIdentifier = appGroupIdentifier
        self.session = WCSession.isSupported() ? .default : nil
        super.init()
    }

    func start(with catalog: CourseCatalog) {
        latestCatalog = catalog

        guard let session else {
            updateDebugStatus("WatchConnectivity is not supported")
            return
        }
        session.delegate = self
        session.activate()
        updateDebugStatus("Activating WatchConnectivity")
    }

    func send(_ catalog: CourseCatalog) {
        latestCatalog = catalog

        guard let session, session.activationState == .activated else {
            pendingCatalog = catalog
            updateDebugStatus("Waiting for WatchConnectivity activation")
            return
        }

        deliver(catalog, using: session)
    }

    private func deliver(_ catalog: CourseCatalog, using session: WCSession) {
        guard session.isPaired else {
            pendingCatalog = catalog
            updateDebugStatus("Apple Watch is not paired")
            return
        }

        if !session.isWatchAppInstalled {
            pendingCatalog = catalog
            updateDebugStatus("Watch app is not installed")
            return
        }

        do {
            let payload = try Self.payload(for: catalogForCurrentSettings(catalog), appGroupIdentifier: appGroupIdentifier)
            try session.updateApplicationContext(payload)
            session.transferUserInfo(payload)

            if session.isReachable {
                session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
            }

            pendingCatalog = nil
            markSynced()
        } catch {
            updateDebugStatus("Failed to sync course catalog: \(error.localizedDescription)")
            assertionFailure("Failed to sync course catalog to Apple Watch: \(error)")
        }
    }

    private func replyWithLatestCatalog(_ replyHandler: ([String: Any]) -> Void) {
        let catalog = catalogForCurrentSettings(latestCatalog ?? CourseStorage.loadCatalog(appGroupIdentifier: appGroupIdentifier))

        do {
            replyHandler(try Self.payload(for: catalog, appGroupIdentifier: appGroupIdentifier))
        } catch {
            assertionFailure("Failed to encode course catalog reply: \(error)")
            replyHandler([:])
        }
    }

    private func sendLatestCatalogMessage(using session: WCSession) {
        let catalog = latestCatalog ?? CourseStorage.loadCatalog(appGroupIdentifier: appGroupIdentifier)

        do {
            let payload = try Self.payload(for: catalogForCurrentSettings(catalog), appGroupIdentifier: appGroupIdentifier)
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
            pendingCatalog = nil
            markSynced()
        } catch {
            updateDebugStatus("Failed to reply to Apple Watch: \(error.localizedDescription)")
            assertionFailure("Failed to encode course catalog message: \(error)")
        }
    }

    private static func payload(for catalog: CourseCatalog, appGroupIdentifier: String) throws -> [String: Any] {
        let displayPolicy = NextItemDisplayPolicy.load(appGroupIdentifier: appGroupIdentifier)
        return [
            CourseStorage.catalogTransferDataKey: try CourseStorage.encodedCatalogData(catalog),
            NextItemDisplayPolicy.durationProgressPercentageKey: displayPolicy.durationProgressPercentage,
            NextItemDisplayPolicy.pointEventGraceMinutesKey: displayPolicy.pointEventGraceMinutes,
            NextItemDisplayPolicy.onlyShowsTodayKey: displayPolicy.onlyShowsToday
        ]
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

    private func markSynced() {
        DispatchQueue.main.async {
            self.lastSyncDate = Date()
            self.debugStatus = "Synced"
        }
    }

    private func updateDebugStatus(_ status: String) {
        DispatchQueue.main.async {
            self.debugStatus = status
        }
    }
}

extension CourseCatalogSyncController: WCSessionDelegate {
    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else {
            updateDebugStatus(error?.localizedDescription ?? "WatchConnectivity activation failed")
            return
        }
        updateDebugStatus("WatchConnectivity activated")
        deliver(pendingCatalog ?? latestCatalog ?? CourseStorage.loadCatalog(appGroupIdentifier: appGroupIdentifier), using: session)
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        guard session.activationState == .activated, let catalog = pendingCatalog ?? latestCatalog else { return }
        deliver(catalog, using: session)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard message["requestCatalog"] as? Bool == true else { return }
        sendLatestCatalogMessage(using: session)
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard message["requestCatalog"] as? Bool == true else {
            replyHandler([:])
            return
        }

        replyWithLatestCatalog(replyHandler)
    }
}
