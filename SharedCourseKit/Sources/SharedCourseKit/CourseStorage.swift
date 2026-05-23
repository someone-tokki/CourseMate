import Foundation

public enum CourseStorage {
    public static let defaultAppGroupIdentifier = "group.com.example.coursemate"
    public static let catalogTransferDataKey = "courseCatalogData"
    private static let catalogKey = "course.catalog.v1"

    public static func loadCatalog(
        appGroupIdentifier: String = defaultAppGroupIdentifier,
        fallback: CourseCatalog = SampleCourseData.catalog
    ) -> CourseCatalog {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        guard let data = defaults.data(forKey: catalogKey) else { return fallback }

        do {
            return try JSONDecoder.courseMate.decode(CourseCatalog.self, from: data)
        } catch {
            return fallback
        }
    }

    public static func saveCatalog(
        _ catalog: CourseCatalog,
        appGroupIdentifier: String = defaultAppGroupIdentifier
    ) throws {
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        let data = try encodedCatalogData(catalog)
        defaults.set(data, forKey: catalogKey)
    }

    public static func saveCatalogData(
        _ data: Data,
        appGroupIdentifier: String = defaultAppGroupIdentifier
    ) throws {
        _ = try decodeCatalog(from: data)
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        defaults.set(data, forKey: catalogKey)
    }

    public static func encodedCatalogData(_ catalog: CourseCatalog) throws -> Data {
        try JSONEncoder.courseMate.encode(catalog)
    }

    public static func decodeCatalog(from data: Data) throws -> CourseCatalog {
        try JSONDecoder.courseMate.decode(CourseCatalog.self, from: data)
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
