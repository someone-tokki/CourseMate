import Foundation

public enum SampleCourseData {
    public static var catalog: CourseCatalog {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current

        let startsOn = calendar.date(from: DateComponents(year: 2026, month: 2, day: 16)) ?? Date()
        let endsOn = calendar.date(from: DateComponents(year: 2026, month: 6, day: 28)) ?? Date()
        let semester = Semester(title: "2026 春季学期", startsOn: startsOn, endsOn: endsOn, isActive: true)
        let eventCategories = EventCategory.defaultCategories
        let examDate = calendar.date(from: DateComponents(year: 2026, month: 6, day: 8, hour: 9, minute: 0)) ?? Date()
        let homeworkDate = calendar.date(from: DateComponents(year: 2026, month: 5, day: 22, hour: 23, minute: 59)) ?? Date()

        return CourseCatalog(
            semesters: [semester],
            courses: [
                Course(
                    semesterID: semester.id,
                    name: "高等数学",
                    location: "教学楼 A203",
                    instructor: "林教授",
                    colorHex: "#2F80ED",
                    occurrences: [
                        CourseOccurrence(weekday: .monday, startHour: 8, startMinute: 30, durationMinutes: 90, location: "教学楼 A203"),
                        CourseOccurrence(weekday: .wednesday, startHour: 8, startMinute: 30, durationMinutes: 90, location: "教学楼 B305")
                    ]
                ),
                Course(
                    semesterID: semester.id,
                    name: "计算机网络",
                    location: "实验楼 401",
                    instructor: "陈老师",
                    colorHex: "#27AE60",
                    occurrences: [
                        CourseOccurrence(weekday: .tuesday, startHour: 14, startMinute: 0, durationMinutes: 120, location: "实验楼 401")
                    ]
                ),
                Course(
                    semesterID: semester.id,
                    name: "大学英语",
                    location: "文科楼 B110",
                    instructor: "Ms. Wang",
                    colorHex: "#EB5757",
                    occurrences: [
                        CourseOccurrence(weekday: .friday, startHour: 10, startMinute: 15, durationMinutes: 90, location: "文科楼 B110")
                    ]
                )
            ],
            eventCategories: eventCategories,
            events: [
                CourseEvent(
                    categoryID: EventCategory.defaultExamID,
                    semesterID: semester.id,
                    title: "高等数学期末考试",
                    happensAt: examDate,
                    location: "教学楼 A203"
                ),
                CourseEvent(
                    categoryID: EventCategory.defaultAssignmentID,
                    semesterID: semester.id,
                    title: "计算机网络实验报告",
                    happensAt: homeworkDate,
                    location: "在线提交"
                )
            ]
        )
    }
}
