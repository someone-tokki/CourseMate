import CryptoKit
import Foundation

extension CourseCatalog {
    // A stale reference from a legacy edit must not prevent opening or exporting the original.
    public func validate(checkReferences: Bool = false) throws {
        let semesterIDs = Set(semesters.map(\.id))
        let courseIDs = Set(courses.map(\.id))
        let categoryIDs = Set(eventCategories.map(\.id))
        guard semesterIDs.count == semesters.count, courseIDs.count == courses.count,
              categoryIDs.count == eventCategories.count,
              Set(events.map(\.id)).count == events.count,
              Set(replacementClasses.map(\.id)).count == replacementClasses.count
        else { throw StorageIssue.malformed }
        for course in courses {
            guard Set(course.occurrences.map(\.id)).count == course.occurrences.count,
                  course.occurrences.allSatisfy({
                      (0..<24).contains($0.startHour) && (0..<60).contains($0.startMinute)
                          && (1...1440).contains($0.durationMinutes)
                  }) else { throw StorageIssue.malformed }
        }
        guard replacementClasses.allSatisfy({ (1...1440).contains($0.durationMinutes) })
        else { throw StorageIssue.malformed }
        guard checkReferences else { return }
        let courseSemesters = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0.semesterID) })
        guard courses.allSatisfy({ semesterIDs.contains($0.semesterID) }),
              replacementClasses.allSatisfy({ courseSemesters[$0.courseID] == $0.semesterID }),
              events.allSatisfy({ event in
                  categoryIDs.contains(event.categoryID)
                      && (event.semesterID.map(semesterIDs.contains) ?? true)
                      && (event.courseID.map(courseIDs.contains) ?? true)
              }) else { throw StorageIssue.malformed }
    }
}

/// Backups retain the exact v1 bytes, including fields unknown to this build.
public struct CatalogBackup: Codable, Sendable {
    public let created: Date
    public let data: Data
    public let preferences: Data?
    private struct Envelope: Codable {
        let version: Int
        let payload: Data
        let checksum: Data
    }

    public init(data: Data, preferences: Data? = nil, created: Date = Date()) {
        self.data = data
        self.preferences = preferences
        self.created = created
    }

    public func encoded() throws -> Data {
        let payload = try JSONEncoder.courseMate.encode(self)
        return try JSONEncoder.courseMate.encode(Envelope(
            version: 1, payload: payload, checksum: Data(SHA256.hash(data: payload))
        ))
    }

    public static func decode(_ bytes: Data) throws -> CatalogBackup {
        let envelope = try JSONDecoder.courseMate.decode(Envelope.self, from: bytes)
        guard envelope.version == 1 else { throw StorageIssue.unsupported }
        guard envelope.checksum == Data(SHA256.hash(data: envelope.payload)) else {
            throw StorageIssue.verificationFailed
        }
        return try JSONDecoder.courseMate.decode(Self.self, from: envelope.payload)
    }

    public func validatedCatalog() throws -> CourseCatalog {
        let catalog = try CourseStorage.decodeCatalog(from: data)
        try catalog.validate(checkReferences: true)
        return catalog
    }
}

/// Stored in the phone's private Application Support, independent of shared defaults.
public struct CatalogSnapshots {
    public enum Slot: String, CaseIterable {
        case original, previous, beforeRestore
    }
    public let directory: URL

    public init(directory: URL = URL.applicationSupportDirectory.appending(path: "CourseMate/Backups")) {
        self.directory = directory
    }

    private func url(_ slot: Slot) -> URL {
        directory.appending(path: slot.rawValue + ".coursemate")
    }

    public func read(_ slot: Slot) throws -> CatalogBackup? {
        let file = url(slot)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try CatalogBackup.decode(Data(contentsOf: file))
    }

    public func keep(_ backup: CatalogBackup, in slot: Slot) throws {
        if slot == .original, try read(slot) != nil { return }
        try write(backup, to: url(slot))
    }

    private func write(_ backup: CatalogBackup, to file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoded = try backup.encoded()
        try encoded.write(to: file, options: .atomic)
        guard try Data(contentsOf: file) == encoded else { throw StorageIssue.verificationFailed }
    }

    // Catalog and preferences live in separate defaults domains. If the phone stops
    // mid-restore, finish preferences only after verifying the new catalog was installed.
    private var pendingURL: URL { directory.appending(path: "restoring.coursemate") }

    public func stageRestore(_ backup: CatalogBackup) throws {
        try write(backup, to: pendingURL)
    }

    public func finishRestore(for currentData: Data?, apply: (Data) throws -> Void) throws {
        guard FileManager.default.fileExists(atPath: pendingURL.path) else { return }
        let backup = try CatalogBackup.decode(Data(contentsOf: pendingURL))
        if backup.data == currentData, let preferences = backup.preferences {
            try apply(preferences)
        }
        try FileManager.default.removeItem(at: pendingURL)
    }
}
