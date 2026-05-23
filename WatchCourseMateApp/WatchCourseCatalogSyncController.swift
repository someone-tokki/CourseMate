import Combine
import Foundation
import SharedCourseKit
import WatchConnectivity
import WidgetKit

final class WatchCourseCatalogSyncController: NSObject, ObservableObject, @unchecked Sendable {
    @Published private(set) var catalog: CourseCatalog

    private let session: WCSession?
    private let appGroupIdentifier: String
    private var hasStartedSession = false

    init(appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) {
        self.appGroupIdentifier = appGroupIdentifier
        self.catalog = CourseStorage.loadCatalog(appGroupIdentifier: appGroupIdentifier)
        self.session = WCSession.isSupported() ? .default : nil
        super.init()
    }

    func start() {
        guard let session else { return }
        if !hasStartedSession {
            session.delegate = self
            session.activate()
            hasStartedSession = true
        }

        if session.activationState == .activated {
            requestLatestCatalog()
        }
    }

    func refresh() {
        let cachedCatalog = CourseStorage.loadCatalog(appGroupIdentifier: appGroupIdentifier)
        Task { @MainActor in
            self.catalog = cachedCatalog
        }
        requestLatestCatalog()
    }

    private nonisolated static func catalogData(from payload: [String: Any]) -> Data? {
        payload[CourseStorage.catalogTransferDataKey] as? Data
    }

    private func requestLatestCatalog() {
        guard let session, session.activationState == .activated else { return }

        receiveDisplayPolicy(from: session.receivedApplicationContext)
        if let data = Self.catalogData(from: session.receivedApplicationContext) {
            receiveCatalogData(data)
        }

        guard session.isReachable else { return }

        session.sendMessage(
            ["requestCatalog": true],
            replyHandler: { [weak self] reply in
                self?.receiveDisplayPolicy(from: reply)
                guard let data = Self.catalogData(from: reply) else { return }
                self?.receiveCatalogData(data)
            },
            errorHandler: { [weak self] _ in
                guard let self else { return }
                let cachedCatalog = CourseStorage.loadCatalog(appGroupIdentifier: self.appGroupIdentifier)
                Task { @MainActor in
                    self.catalog = cachedCatalog
                }
            }
        )
    }

    private func receiveCatalogData(_ data: Data) {
        do {
            let catalog = try CourseStorage.decodeCatalog(from: data)
            try CourseStorage.saveCatalogData(data, appGroupIdentifier: appGroupIdentifier)
            Task { @MainActor in
                self.catalog = catalog
                WidgetCenter.shared.reloadAllTimelines()
            }
        } catch {
            assertionFailure("Failed to receive course catalog from iPhone: \(error)")
        }
    }

    private func receiveDisplayPolicy(from payload: [String: Any]) {
        let currentPolicy = NextItemDisplayPolicy.load(appGroupIdentifier: appGroupIdentifier)
        let policy = NextItemDisplayPolicy(
            durationProgressPercentage: payload[NextItemDisplayPolicy.durationProgressPercentageKey] as? Int ?? currentPolicy.durationProgressPercentage,
            pointEventGraceMinutes: payload[NextItemDisplayPolicy.pointEventGraceMinutesKey] as? Int ?? currentPolicy.pointEventGraceMinutes,
            onlyShowsToday: payload[NextItemDisplayPolicy.onlyShowsTodayKey] as? Bool ?? currentPolicy.onlyShowsToday
        )
        NextItemDisplayPolicy.save(policy, appGroupIdentifier: appGroupIdentifier)
    }
}

extension WatchCourseCatalogSyncController: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        requestLatestCatalog()
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        receiveDisplayPolicy(from: applicationContext)
        guard let data = Self.catalogData(from: applicationContext) else { return }
        receiveCatalogData(data)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        receiveDisplayPolicy(from: userInfo)
        guard let data = Self.catalogData(from: userInfo) else { return }
        receiveCatalogData(data)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receiveDisplayPolicy(from: message)
        guard let data = Self.catalogData(from: message) else { return }
        receiveCatalogData(data)
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif
}
