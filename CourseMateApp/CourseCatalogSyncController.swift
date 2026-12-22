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
    private var fileRevision: Int?

    init(appGroupIdentifier: String = CourseStorage.defaultAppGroupIdentifier) {
        self.appGroupIdentifier = appGroupIdentifier
        self.session = WCSession.isSupported() ? .default : nil
        super.init()
    }

    @MainActor func start() {
        guard let session else { debugStatus = "Watch unavailable"; return }
        session.delegate = self
        if session.activationState != .activated { session.activate() }
    }

    @MainActor func send(_ catalog: CourseCatalog) {
        guard let session else { return }
        do {
            let shared = try CourseStorage.sharedDefaults(appGroupIdentifier)
            let previous = shared.integer(forKey: WatchSnapshot.revisionKey)
            let revision = max(previous + 1, Int(Date().timeIntervalSince1970 * 1000))
            let next = try WatchSnapshot(
                catalog: catalog,
                currentSemesterOnly: shared.string(forKey: AppSettings.watchSyncScopeKey) != WatchSyncScope.allSemesters.rawValue,
                showsEvents: shared.object(forKey: AppSettings.globallyShowsEventsOnWatchKey) as? Bool ?? true,
                revision: revision,
                policy: NextItemDisplayPolicy.load(appGroupIdentifier: appGroupIdentifier),
                language: AppLanguage.load(appGroupIdentifier: appGroupIdentifier)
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
            debugStatus = latest.language.localized("等待手表确认", "Waiting for Watch confirmation")
        } catch let error as WCError where error.code == .payloadTooLarge {
            do { try sendFile(latest, using: session) }
            catch { debugStatus = error.localizedDescription }
        } catch {
            debugStatus = error.localizedDescription
        }
    }

    @MainActor private func sendFile(_ packet: WatchSnapshot, using session: WCSession) throws {
        let transfers = session.outstandingFileTransfers.filter { $0.file.metadata?[WatchSnapshot.revisionKey] != nil }
        guard !transfers.contains(where: { $0.file.metadata?[WatchSnapshot.revisionKey] as? Int == packet.revision }) else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: "CourseMate-\(UUID().uuidString).json")
        try packet.data.write(to: url, options: .atomic)
        lock.withLock { fileRevision = packet.revision }
        session.transferFile(url, metadata: packet.metadata)
        for old in transfers { old.cancel() }
        debugStatus = packet.language.localized("课表较大，正在通过文件同步", "Large schedule, sending as a file")
    }

    @MainActor private func acknowledge(_ revision: Int) {
        guard let latest, latest.revision == revision else { return }
        lastSyncDate = Date()
        debugStatus = latest.language.localized("已同步", "Synced")
    }

    private func reply(to message: [String: Any]) -> [String: Any]? {
        guard message["requestCatalog"] as? Bool == true else { return nil }
        let (packet, file) = lock.withLock { (snapshot, fileRevision) }
        guard let packet else { return nil }
        guard packet.revision == file else { return packet.message }

        // A file can arrive when the watch can't send an acknowledgement. On reconnect
        // either confirm the cached revision or retry, never send the oversized payload.
        let cached = message[WatchSnapshot.revisionKey] as? Int
        Task { @MainActor in
            guard self.latest?.revision == packet.revision else { return }
            if cached == packet.revision {
                self.acknowledge(packet.revision)
            } else if let session = self.session {
                self.deliverLatest(using: session)
            }
        }
        return nil
    }
}

extension CourseCatalogSyncController: WCSessionDelegate {
    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard let revision = fileTransfer.file.metadata?[WatchSnapshot.revisionKey] as? Int else { return }
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        guard let message = error?.localizedDescription else { return }
        Task { @MainActor in
            guard self.latest?.revision == revision else { return }
            self.debugStatus = message
        }
    }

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
            Task { @MainActor in self.acknowledge(revision) }
        } else if let response = reply(to: message) {
            session.sendMessage(response, replyHandler: nil, errorHandler: nil)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler(reply(to: message) ?? [:])
    }
}
