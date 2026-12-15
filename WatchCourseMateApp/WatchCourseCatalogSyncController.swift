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

    func refresh() { requestLatestCatalog() }

    private func requestLatestCatalog() {
        guard let session, session.activationState == .activated else { return }
        receive(session.receivedApplicationContext)
        guard session.isReachable else { return }
        session.sendMessage(["requestCatalog": true], replyHandler: { [weak self] reply in
            self?.receive(reply)
        }, errorHandler: nil)
    }

    private func receive(_ message: [String: Any]) {
        guard let packet = WatchSnapshot(message: message) else { return }
        Task { @MainActor in
            do {
                let shared = try CourseStorage.sharedDefaults(appGroupIdentifier)
                let last = shared.integer(forKey: WatchSnapshot.revisionKey)
                if packet.shouldAccept(after: last) {
                    let next = try CourseStorage.decodeCatalog(from: packet.data)
                    try CourseStorage.saveCatalogData(packet.data, appGroupIdentifier: appGroupIdentifier)
                    NextItemDisplayPolicy.save(packet.policy, appGroupIdentifier: appGroupIdentifier)
                    shared.set(packet.revision, forKey: WatchSnapshot.revisionKey)
                    catalog = next
                    WidgetCenter.shared.reloadAllTimelines()
                }
                guard packet.revision > 0, packet.revision >= last, session?.isReachable == true else { return }
                session?.sendMessage([WatchSnapshot.acknowledgementKey: packet.revision], replyHandler: nil, errorHandler: nil)
            } catch {
                // Never replace the last good cache or acknowledge an invalid update.
                return
            }
        }
    }
}

extension WatchCourseCatalogSyncController: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if state == .activated { requestLatestCatalog() }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) { receive(userInfo) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
}
