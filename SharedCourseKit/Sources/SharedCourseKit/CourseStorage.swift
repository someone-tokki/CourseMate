import Foundation

public enum StorageIssue: Error, Equatable {
    case inaccessible, malformed, unsupported, changed, verificationFailed
}

public enum CourseStorage {
    public static let defaultAppGroupIdentifier =
        Bundle.main.object(forInfoDictionaryKey: "CourseMateAppGroup") as? String ?? ""
    public static let catalogTransferDataKey = "courseCatalogData"
    public static let catalogKey = "course.catalog.v1"

    public static func sharedDefaults(_ group: String = defaultAppGroupIdentifier) throws -> UserDefaults {
        guard !group.isEmpty else { throw StorageIssue.inaccessible }
        #if os(iOS) || os(watchOS)
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
        else { throw StorageIssue.inaccessible }
        #endif
        guard let suite = UserDefaults(suiteName: group) else { throw StorageIssue.inaccessible }
        return suite
    }

    public static func rawCatalogData(appGroupIdentifier group: String = defaultAppGroupIdentifier) throws -> Data? {
        let defaults = try sharedDefaults(group)
        guard let object = defaults.object(forKey: catalogKey) else { return nil }
        guard let data = object as? Data else { throw StorageIssue.malformed }
        return data
    }

    public static func readCatalog(appGroupIdentifier: String = defaultAppGroupIdentifier) throws -> CourseCatalog? {
        try rawCatalogData(appGroupIdentifier: appGroupIdentifier).map(decodeCatalog)
    }

    // Only for read-only surfaces. Writers must distinguish absence from a failed read.
    public static func loadCatalog(appGroupIdentifier: String = defaultAppGroupIdentifier) -> CourseCatalog {
        (try? readCatalog(appGroupIdentifier: appGroupIdentifier)) ?? CourseCatalog()
    }

    public static func saveCatalogData(
        _ data: Data,
        appGroupIdentifier: String = defaultAppGroupIdentifier
    ) throws {
        _ = try decodeCatalog(from: data)
        let defaults = try sharedDefaults(appGroupIdentifier)
        let original = defaults.object(forKey: catalogKey)
        defaults.set(data, forKey: catalogKey)
        guard defaults.data(forKey: catalogKey) == data else {
            defaults.set(original, forKey: catalogKey)
            throw StorageIssue.verificationFailed
        }
    }

    public static func encodedCatalogData(_ catalog: CourseCatalog) throws -> Data {
        try JSONEncoder.courseMate.encode(catalog)
    }

    public static func decodeCatalog(from data: Data) throws -> CourseCatalog {
        struct Header: Decodable { let schemaVersion: Int? }
        let header = try JSONDecoder().decode(Header.self, from: data)
        guard (header.schemaVersion ?? 1) == 1 else { throw StorageIssue.unsupported }
        let catalog = try JSONDecoder.courseMate.decode(CourseCatalog.self, from: data)
        try catalog.validate()
        return catalog
    }
}

extension JSONEncoder {
    static var courseMate: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static var courseMate: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
