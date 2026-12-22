import Foundation
import Testing
@testable import SharedCourseKit

@Test func legacyCatalogStaysReadableAndNewWritesDeclareTheirSchema() throws {
    let legacy = Data(#"{"semesters":[],"courses":[]}"#.utf8)
    let backup = try CatalogBackup.decode(CatalogBackup(data: legacy).encoded())
    #expect(backup.data == legacy)
    let current = try CourseStorage.encodedCatalogData(backup.validatedCatalog())
    let json = try #require(try JSONSerialization.jsonObject(with: current) as? [String: Any])
    #expect(json["schemaVersion"] as? Int == 1)
    #expect(try CourseStorage.decodeCatalog(from: current) == CourseCatalog())

    let group = "version-check." + UUID().uuidString
    let suite = try CourseStorage.sharedDefaults(group)
    defer { suite.removePersistentDomain(forName: group) }
    try CourseStorage.saveCatalogData(legacy, appGroupIdentifier: group)
    let newer = Data(#"{"schemaVersion":2,"unexpected":true}"#.utf8)
    #expect(throws: StorageIssue.unsupported) { try CourseStorage.saveCatalogData(newer, appGroupIdentifier: group) }
    #expect(throws: StorageIssue.unsupported) { try CatalogBackup(data: newer).validatedCatalog() }
    #expect(try CourseStorage.rawCatalogData(appGroupIdentifier: group) == legacy)
}

@Test func storageDistinguishesMissingEmptyAndDamaged() throws {
    let group = "test." + UUID().uuidString
    let suite = try CourseStorage.sharedDefaults(group)
    defer { suite.removePersistentDomain(forName: group) }
    #expect(try CourseStorage.readCatalog(appGroupIdentifier: group) == nil)
    let raw = try CourseStorage.encodedCatalogData(CourseCatalog())
    try CourseStorage.saveCatalogData(raw, appGroupIdentifier: group)
    #expect(try CourseStorage.readCatalog(appGroupIdentifier: group) == CourseCatalog())
    let broken = Data("broken".utf8)
    suite.set(broken, forKey: CourseStorage.catalogKey)
    #expect(throws: (any Error).self) { try CourseStorage.readCatalog(appGroupIdentifier: group) }
    #expect(throws: (any Error).self) { try CourseStorage.saveCatalogData(broken, appGroupIdentifier: group) }
    #expect(try CourseStorage.rawCatalogData(appGroupIdentifier: group) == broken)
    #expect(throws: StorageIssue.inaccessible) { try CourseStorage.readCatalog(appGroupIdentifier: "") }
}

@Test func preservesOriginalAndRejectsCorruptOrIncompatibleBackups() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let snapshots = CatalogSnapshots(directory: folder)
    var catalog = SampleCourseData.catalog
    catalog.events[0].courseID = catalog.courses[0].id
    catalog.events[0].isCompleted = true
    let raw = try CourseStorage.encodedCatalogData(catalog)
    let backup = CatalogBackup(data: raw, preferences: Data([1, 2, 3]))
    try snapshots.keep(backup, in: .original)
    try snapshots.keep(CatalogBackup(data: Data()), in: .original)
    let first = try #require(try snapshots.read(.original))
    #expect(first.data == raw)
    #expect(first.preferences == backup.preferences)
    #expect(try first.validatedCatalog() == catalog)
    var envelope = try #require(try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any])
    envelope["version"] = 2
    #expect(throws: StorageIssue.unsupported) { try CatalogBackup.decode(JSONSerialization.data(withJSONObject: envelope)) }
    envelope["version"] = 1
    envelope["payload"] = ""
    #expect(throws: StorageIssue.verificationFailed) { try CatalogBackup.decode(JSONSerialization.data(withJSONObject: envelope)) }
    catalog.events[0].courseID = UUID()
    #expect(throws: StorageIssue.malformed) { try catalog.validate(checkReferences: true) }
    let badDirectory = folder.appending(path: "file")
    try Data().write(to: badDirectory)
    #expect(throws: (any Error).self) { try CatalogSnapshots(directory: badDirectory).keep(backup, in: .previous) }
    #expect(try snapshots.read(.original)?.data == raw)
}

@Test func interruptedRestoreOnlyAppliesMatchingPreferences() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let snapshots = CatalogSnapshots(directory: folder)
    let old = try CourseStorage.encodedCatalogData(CourseCatalog())
    let new = try CourseStorage.encodedCatalogData(SampleCourseData.catalog)
    let backup = CatalogBackup(data: new, preferences: Data([4]))
    try snapshots.stageRestore(backup)
    try snapshots.finishRestore(for: old) { _ in Issue.record("Preferences applied before the catalog") }
    try snapshots.stageRestore(backup)
    var preferences: Data?
    try snapshots.finishRestore(for: new) { preferences = $0 }
    #expect(preferences == Data([4]))
    try snapshots.finishRestore(for: new) { _ in Issue.record("Replayed a completed restore") }
    let future = Data(#"{"schemaVersion":2,"semesters":[],"courses":[]}"#.utf8)
    #expect(throws: StorageIssue.unsupported) { try CourseStorage.decodeCatalog(from: future) }
}

@Test func portableBackupRestoresTwiceWithoutDuplicatingRecords() throws {
    let group = "restore." + UUID().uuidString
    let destination = try CourseStorage.sharedDefaults(group)
    defer { destination.removePersistentDomain(forName: group) }
    var source = SampleCourseData.catalog
    let course = source.courses[0]
    source.events[0].courseID = course.id
    source.events[1].isCompleted = true
    source.courses[1].isVisibleInSchedule = false
    source.replacementClasses.append(ReplacementClass(
        semesterID: course.semesterID, courseID: course.id, kind: .cancellation,
        occurrenceID: course.occurrences[0].id, startsAt: source.semesters[0].startsOn, durationMinutes: 90
    ))
    source.semesters.append(Semester(title: "Other", startsOn: source.semesters[0].startsOn,
                                   endsOn: source.semesters[0].endsOn))
    let bytes = try CourseStorage.encodedCatalogData(source)
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: file) }
    try CatalogBackup(data: bytes).encoded().write(to: file)
    for _ in 0..<2 {
        let restored = try CatalogBackup.decode(Data(contentsOf: file))
        #expect(try restored.validatedCatalog() == source)
        try CourseStorage.saveCatalogData(restored.data, appGroupIdentifier: group)
        #expect(try CourseStorage.rawCatalogData(appGroupIdentifier: group) == bytes)
        #expect(try CourseStorage.readCatalog(appGroupIdentifier: group) == source)
    }
}
