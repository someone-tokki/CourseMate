import SharedCourseKit
import SwiftUI

struct CourseImportPreviewView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @EnvironmentObject private var store: CourseStore
    @Environment(\.dismiss) private var dismiss

    let preview: CourseImportPreview

    @State private var didImport = false

    private var text: AppText {
        appSettings.text
    }

    var body: some View {
        NavigationStack {
            List {
                summarySection
                if !preview.errors.isEmpty {
                    issueSection(
                        title: text.localized("需要修正", "Needs Fixes"),
                        issues: preview.errors,
                        tint: .red
                    )
                }
                if !preview.warnings.isEmpty {
                    issueSection(
                        title: text.localized("可导入提醒", "Import Warnings"),
                        issues: preview.warnings,
                        tint: .orange
                    )
                }
                coursesSection
            }
            .navigationTitle(text.localized("导入预览", "Import Preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text.cancelButton) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(text.localized("确认导入", "Import")) {
                        store.importCourses(preview.courses)
                        didImport = !store.saveFailed
                    }
                    .disabled(!preview.canImport || didImport)
                }
            }
            .alert(text.localized("导入完成", "Import Complete"), isPresented: $didImport) {
                Button(text.doneButton) {
                    dismiss()
                }
            } message: {
                Text(text.localized("课程已添加到当前学期。", "Courses were added to the current semester."))
            }
        }
    }

    private var summarySection: some View {
        Section {
            LabeledContent(text.localized("可导入课程", "Importable Courses")) {
                Text("\(preview.courses.count)")
            }
            LabeledContent(text.localized("错误", "Errors")) {
                Text("\(preview.errors.count)")
                    .foregroundStyle(preview.errors.isEmpty ? Color.secondary : Color.red)
            }
            LabeledContent(text.localized("提醒", "Warnings")) {
                Text("\(preview.warnings.count)")
                    .foregroundStyle(preview.warnings.isEmpty ? Color.secondary : Color.orange)
            }
        } footer: {
            if preview.canImport {
                Text(text.localized("确认后会把这些课程导入当前选中的学期。", "Import will add these courses to the selected semester."))
            } else if preview.errors.isEmpty {
                Text(text.localized("所有课程均已存在，无需再次导入。", "All courses are already present."))
            } else {
                Text(text.localized("请修正错误后重新选择 CSV 文件。", "Fix the errors and choose the CSV file again."))
            }
        }
    }

    private func issueSection(title: String, issues: [CourseImportIssue], tint: Color) -> some View {
        Section(title) {
            ForEach(issues) { issue in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(tint)
                    VStack(alignment: .leading, spacing: 3) {
                        if let line = issue.line {
                            Text(text.localized("第 \(line) 行", "Line \(line)"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(issue.message)
                    }
                }
            }
        }
    }

    private var coursesSection: some View {
        Section(text.localized("课程", "Courses")) {
            if preview.courses.isEmpty {
                ContentUnavailableView(
                    text.localized("没有可导入课程", "No Importable Courses"),
                    systemImage: "tray",
                    description: Text(text.localized("CSV 中没有通过校验的课程。", "No courses in the CSV passed validation."))
                )
            } else {
                ForEach(preview.courses) { course in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 8) {
                            if !course.instructor.isEmpty {
                                Label(course.instructor, systemImage: "person")
                            }
                            ForEach(course.occurrences) { occurrence in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(occurrenceSummary(occurrence))
                                    if !occurrence.location.isEmpty {
                                        Text(occurrence.location)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .font(.subheadline)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(course.name)
                                .font(.headline)
                            Text(text.localized("\(course.occurrences.count) 个上课时间", "\(course.occurrences.count) class times"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func occurrenceSummary(_ occurrence: CourseOccurrence) -> String {
        let startsAt = String(format: "%02d:%02d", occurrence.startHour, occurrence.startMinute)
        let endTotalMinutes = occurrence.startHour * 60 + occurrence.startMinute + occurrence.durationMinutes
        let endsAt = String(format: "%02d:%02d", (endTotalMinutes / 60) % 24, endTotalMinutes % 60)
        let weekText: String
        switch occurrence.weekPattern {
        case .everyWeek:
            weekText = text.everyWeekOption
        case .oddWeeks:
            weekText = text.oddWeeksOption
        case .evenWeeks:
            weekText = text.evenWeeksOption
        case .custom:
            weekText = text.localized("第 \(formatWeeks(occurrence.weekNumbers)) 周", "Weeks \(formatWeeks(occurrence.weekNumbers))")
        }
        return "\(occurrence.weekday.fullTitle(language: appSettings.language)) \(startsAt)-\(endsAt) · \(weekText)"
    }

    private func formatWeeks(_ weekNumbers: [Int]) -> String {
        weekNumbers.map(String.init).joined(separator: ",")
    }
}
