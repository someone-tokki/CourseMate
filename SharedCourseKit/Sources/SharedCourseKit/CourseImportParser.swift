import Foundation

public struct CourseImportPreview: Identifiable {
    public let id = UUID()
    public var courses: [Course]
    public var issues: [CourseImportIssue]

    public var errors: [CourseImportIssue] {
        issues.filter { $0.severity == .error }
    }

    public var warnings: [CourseImportIssue] {
        issues.filter { $0.severity == .warning }
    }

    public var canImport: Bool {
        !courses.isEmpty && errors.isEmpty
    }
}

public struct CourseImportIssue: Identifiable, Equatable {
    public enum Severity: Equatable {
        case error
        case warning
    }

    public let id = UUID()
    public var line: Int?
    public var severity: Severity
    public var message: String
}

public enum CourseImportParser {
    static let missingPlaceholder = "__MISSING__"

    private static let expectedHeader = [
        "course_key",
        "course_name",
        "instructor",
        "weekday",
        "start_time",
        "end_time",
        "duration_minutes",
        "location",
        "week_pattern",
        "week_numbers",
        "start_period",
        "end_period",
        "notes"
    ]

    private static let importColors = [
        "#2563EB", "#06B6D4", "#14B8A6", "#22C55E", "#A3E635", "#FACC15",
        "#FB923C", "#F43F5E", "#EC4899", "#A855F7", "#6366F1", "#64748B"
    ]

    public static func parse(_ csv: String, semester: Semester, existing: [Course] = []) -> CourseImportPreview {
        var issues: [CourseImportIssue] = []
        let rows: [[String]]

        do {
            rows = try parseCSVRows(csv.hasPrefix("\u{FEFF}") ? String(csv.dropFirst()) : csv)
        } catch {
            return CourseImportPreview(
                courses: [],
                issues: [
                    CourseImportIssue(line: nil, severity: .error, message: "CSV 格式无法解析：\(error.localizedDescription)")
                ]
            )
        }

        guard let header = rows.first else {
            return CourseImportPreview(
                courses: [],
                issues: [
                    CourseImportIssue(line: nil, severity: .error, message: "CSV 文件为空。")
                ]
            )
        }

        if header.map(normalizedHeaderValue) != expectedHeader {
            issues.append(
                CourseImportIssue(
                    line: 1,
                    severity: .error,
                    message: "CSV 表头不符合课程导入格式。请使用复制的 Prompt 重新生成。"
                )
            )
        }

        var groups: [String: CourseImportCourseDraft] = [:]
        var groupOrder: [String] = []

        for (rowIndex, row) in rows.dropFirst().enumerated() {
            let lineNumber = rowIndex + 2
            guard !row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                continue
            }

            guard row.count == expectedHeader.count else {
                issues.append(
                    CourseImportIssue(
                        line: lineNumber,
                        severity: .error,
                        message: "这一行有 \(row.count) 个字段，但需要 \(expectedHeader.count) 个字段。"
                    )
                )
                continue
            }

            let record = CourseImportRecord(row: row)
            guard let courseName = record.courseName else {
                issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "缺少课程名称。"))
                continue
            }

            guard let weekday = record.weekday else {
                issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "缺少或无法识别星期。"))
                continue
            }

            guard let startTime = record.startTime, let endTime = record.endTime else {
                if record.startPeriod != nil, record.endPeriod != nil {
                    issues.append(
                        CourseImportIssue(
                            line: lineNumber,
                            severity: .error,
                            message: "只有节次但没有具体时间。当前版本需要 HH:mm 开始和结束时间才能导入。"
                        )
                    )
                } else {
                    issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "缺少具体上课时间。"))
                }
                continue
            }

            guard endTime.totalMinutes > startTime.totalMinutes else {
                issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "结束时间必须晚于开始时间。"))
                continue
            }

            guard let weekPattern = record.weekPattern else {
                issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "周次规则不合法。"))
                continue
            }

            let weekNumbers = parseWeekNumbers(record.weekNumbersText)
            if weekPattern == .custom && weekNumbers.isEmpty {
                issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "custom 周次需要有效的 week_numbers。"))
                continue
            }

            let durationMinutes = endTime.totalMinutes - startTime.totalMinutes
            if normalizedValue(row[6]) != nil && record.durationMinutes != durationMinutes {
                issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "持续时间应为 \(durationMinutes) 分钟，请核对起止时间。"))
                continue
            }
            let occurrence = CourseOccurrence(
                weekday: weekday,
                startHour: startTime.hour,
                startMinute: startTime.minute,
                durationMinutes: durationMinutes,
                location: record.location ?? "",
                weekPattern: weekPattern,
                weekNumbers: weekPattern == .custom ? weekNumbers : [],
                startPeriod: record.startPeriod,
                endPeriod: record.endPeriod
            )

            let key = record.courseKey ?? normalizedCourseKey(courseName)
            if groups[key] == nil {
                groups[key] = CourseImportCourseDraft(
                    key: key,
                    name: courseName,
                    instructor: record.instructor ?? "",
                    occurrences: []
                )
                groupOrder.append(key)
            }

            guard let group = groups[key], group.name == courseName,
                  group.instructor.isEmpty || record.instructor == nil || group.instructor == record.instructor else {
                issues.append(CourseImportIssue(line: lineNumber, severity: .error, message: "同一课程编号对应多个名称或教师。"))
                continue
            }
            if group.occurrences.contains(where: { $0.sameSchedule(as: occurrence) }) {
                issues.append(CourseImportIssue(line: lineNumber, severity: .warning, message: "已跳过重复的上课时间。"))
                continue
            }

            if record.instructor == nil {
                issues.append(CourseImportIssue(line: lineNumber, severity: .warning, message: "\(courseName) 缺少教师，将留空。"))
            }
            if record.location == nil {
                issues.append(CourseImportIssue(line: lineNumber, severity: .warning, message: "\(courseName) 缺少地点，将留空。"))
            }

            groups[key]?.append(occurrence: occurrence, instructor: record.instructor)
        }

        let parsed = groupOrder.enumerated().compactMap { index, key -> Course? in
            guard let draft = groups[key] else { return nil }
            let defaultLocation = draft.occurrences.first { !$0.location.isEmpty }?.location ?? ""
            return Course(
                semesterID: semester.id,
                name: draft.name,
                location: defaultLocation,
                instructor: draft.instructor,
                colorHex: importColors[index % importColors.count],
                startsOn: semester.startsOn,
                endsOn: semester.endsOn,
                isVisibleInSchedule: true,
                occurrences: draft.occurrences
            )
        }

        var courses: [Course] = []
        for course in parsed {
            if existing.contains(where: { $0.sameSchedule(as: course) }) || courses.contains(where: { $0.sameSchedule(as: course) }) {
                issues.append(CourseImportIssue(line: nil, severity: .warning, message: "已跳过重复课程「\(course.name)」。"))
            } else {
                courses.append(course)
            }
        }
        if parsed.isEmpty && !issues.contains(where: { $0.severity == .error }) {
            issues.append(CourseImportIssue(line: nil, severity: .error, message: "没有找到可导入课程。"))
        }

        return CourseImportPreview(courses: courses, issues: issues)
    }

    private static func parseCSVRows(_ csv: String) throws -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var isInsideQuotes = false
        var index = csv.startIndex

        while index < csv.endIndex {
            let character = csv[index]

            if character == "\"" {
                let next = csv.index(after: index)
                if isInsideQuotes, next < csv.endIndex, csv[next] == "\"" {
                    field.append("\"")
                    index = csv.index(after: next)
                    continue
                }
                isInsideQuotes.toggle()
            } else if character == ",", !isInsideQuotes {
                row.append(field)
                field = ""
            } else if character.isNewline, !isInsideQuotes {
                row.append(field)
                field = ""
                if !row.allSatisfy({ $0.isEmpty }) {
                    rows.append(row)
                }
                row = []

                let next = csv.index(after: index)
                if character == "\r", next < csv.endIndex, csv[next] == "\n" {
                    index = csv.index(after: next)
                    continue
                }
            } else {
                field.append(character)
            }

            index = csv.index(after: index)
        }

        if isInsideQuotes {
            throw CourseImportParseError.unclosedQuote
        }

        row.append(field)
        if !row.allSatisfy({ $0.isEmpty }) {
            rows.append(row)
        }

        return rows
    }

    private static func normalizedHeaderValue(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    fileprivate static func normalizedValue(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != missingPlaceholder else { return nil }
        return trimmed
    }

    private static func normalizedCourseKey(_ courseName: String) -> String {
        let lowered = courseName.lowercased()
        let allowed = lowered.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return "_"
        }
        let compacted = String(allowed)
            .split(separator: "_")
            .joined(separator: "_")
        return compacted.isEmpty ? UUID().uuidString : compacted
    }

    public static func parseWeekNumbers(_ text: String?) -> [Int] {
        guard let text, text.utf8.count <= 4096 else { return [] }
        let normalized = text
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "周", with: "")
            .replacingOccurrences(of: "Weeks", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Week", with: "", options: .caseInsensitive)
        var weeks = Set<Int>()
        for part in normalized.split(separator: ",", omittingEmptySubsequences: false) {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false)
            guard (1...2).contains(bounds.count),
                  let lower = Int(bounds[0].trimmingCharacters(in: .whitespacesAndNewlines)),
                  let upper = Int(bounds[bounds.count - 1].trimmingCharacters(in: .whitespacesAndNewlines)),
                  lower > 0, upper >= lower, upper <= 520 else { return [] }
            weeks.formUnion(lower...upper)
        }
        return weeks.sorted()
    }
}

private extension CourseOccurrence {
    func sameSchedule(as other: Self) -> Bool {
        var copy = self
        copy.id = other.id
        return copy == other
    }
}

extension Course {
    public func sameSchedule(as other: Course) -> Bool {
        guard semesterID == other.semesterID, name == other.name, instructor == other.instructor,
              occurrences.count == other.occurrences.count else { return false }
        var unmatched = other.occurrences
        for item in occurrences {
            guard let index = unmatched.firstIndex(where: { $0.sameSchedule(as: item) }) else { return false }
            unmatched.remove(at: index)
        }
        return true
    }
}

private struct CourseImportCourseDraft {
    var key: String
    var name: String
    var instructor: String
    var occurrences: [CourseOccurrence]

    mutating func append(occurrence: CourseOccurrence, instructor newInstructor: String?) {
        if instructor.isEmpty, let newInstructor {
            instructor = newInstructor
        }
        occurrences.append(occurrence)
    }
}

private struct CourseImportRecord {
    var courseKey: String?
    var courseName: String?
    var instructor: String?
    var weekday: Weekday?
    var startTime: CourseImportTime?
    var endTime: CourseImportTime?
    var durationMinutes: Int?
    var location: String?
    var weekPattern: WeekPattern?
    var weekNumbersText: String?
    var startPeriod: Int?
    var endPeriod: Int?

    init(row: [String]) {
        courseKey = CourseImportParser.normalizedValue(row[0])
        courseName = CourseImportParser.normalizedValue(row[1])
        instructor = CourseImportParser.normalizedValue(row[2])
        weekday = Weekday(importValue: CourseImportParser.normalizedValue(row[3]))
        startTime = CourseImportTime(CourseImportParser.normalizedValue(row[4]))
        endTime = CourseImportTime(CourseImportParser.normalizedValue(row[5]))
        durationMinutes = CourseImportParser.normalizedValue(row[6]).flatMap(Int.init)
        location = CourseImportParser.normalizedValue(row[7])
        weekPattern = WeekPattern(importValue: CourseImportParser.normalizedValue(row[8]))
        weekNumbersText = CourseImportParser.normalizedValue(row[9])
        startPeriod = CourseImportParser.normalizedValue(row[10]).flatMap(Int.init)
        endPeriod = CourseImportParser.normalizedValue(row[11]).flatMap(Int.init)
    }
}

private struct CourseImportTime {
    var hour: Int
    var minute: Int

    var totalMinutes: Int {
        hour * 60 + minute
    }

    init?(_ value: String?) {
        guard let value else { return nil }
        let parts = value.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute)
        else { return nil }
        self.hour = hour
        self.minute = minute
    }
}

private enum CourseImportParseError: LocalizedError {
    case unclosedQuote

    var errorDescription: String? {
        switch self {
        case .unclosedQuote:
            "存在未闭合的引号。"
        }
    }
}

private extension Weekday {
    init?(importValue: String?) {
        guard let importValue else { return nil }
        switch importValue.lowercased() {
        case "monday": self = .monday
        case "tuesday": self = .tuesday
        case "wednesday": self = .wednesday
        case "thursday": self = .thursday
        case "friday": self = .friday
        case "saturday": self = .saturday
        case "sunday": self = .sunday
        default: return nil
        }
    }
}

private extension WeekPattern {
    init?(importValue: String?) {
        guard let importValue else {
            self = .everyWeek
            return
        }

        switch importValue {
        case "everyWeek": self = .everyWeek
        case "oddWeeks": self = .oddWeeks
        case "evenWeeks": self = .evenWeeks
        case "custom": self = .custom
        default: return nil
        }
    }
}
