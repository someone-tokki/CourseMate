import SharedCourseKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(_ data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw StorageIssue.malformed }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct RestorePreview: Identifiable {
    let id = UUID()
    let backup: CatalogBackup
    let catalog: CourseCatalog
}

private enum ImportFile {
    case backup
    case courses(Semester)

    var contentTypes: [UTType] {
        switch self {
        case .backup: [.json]
        case .courses: [.commaSeparatedText, .plainText, .text]
        }
    }
}

struct DataBackupView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var settings: AppSettings
    @State private var importing = false
    @State private var importFile = ImportFile.backup
    @State private var courseImport: CourseImportRequest?
    @State private var copiedPrompt = false
    @State private var exporting = false
    @State private var document: BackupDocument?
    @State private var preview: RestorePreview?
    @State private var creatingSemester = false
    @State private var errorMessage: String?
    private var text: AppText { settings.text }
    private var legacy: Data? { UserDefaults.standard.data(forKey: CourseStorage.catalogKey) }

    var body: some View {
        Form {
            if store.state != .ready {
                Section {
                    Label(explanation, systemImage: store.state == .missing ? "calendar" : "exclamationmark.shield")
                    if store.state == .missing {
                        Button(text.localized("新建学期", "Create Semester")) { creatingSemester = true }
                    }
                    Button(text.localized("重新读取课表", "Retry Reading Schedule")) { store.reload() }
                } footer: {
                    Text(text.localized("读取成功前不会覆盖课表或更新手表、日历和提醒。", "Sync and reminders stay paused until the schedule is available."))
                }
            }
            if store.state == .ready {
                courseImportSection
            }
            if store.state == .ready || store.state == .snapshotFailed {
                Section {
                    Text(summary(store.catalog))
                    Button {
                        attempt { export(try store.currentBackup().encoded()) }
                    } label: {
                        Label(text.localized("导出完整课表", "Export Full Schedule"), systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text(text.localized("备份课表", "Back Up Schedule"))
                } footer: {
                    Text(text.localized("包含所有学期、事件、校历和可迁移设置。文件未经加密，请妥善保管。", "Includes all semesters, events, calendar markers and portable preferences. Keep this unencrypted file private."))
                }
            }
            if store.state == .damaged, let bytes = store.originalBytes {
                Button(text.localized("导出原始数据", "Export Original Data")) { export(bytes) }
            }
            if store.state != .inaccessible {
                Section {
                    Button {
                        importFile = .backup
                        importing = true
                    } label: {
                        Label(text.localized("从文件恢复", "Restore from File"), systemImage: "folder")
                    }
                    if let legacy, legacy != store.originalBytes {
                        Button(text.localized("查看旧版本机课表", "Review Legacy Schedule")) {
                            attempt { try review(CatalogBackup(data: legacy)) }
                        }
                    }
                    ForEach(CatalogSnapshots.Slot.allCases, id: \.self) { slot in
                        if let backup = try? store.snapshots.read(slot) {
                            Button {
                                attempt { try review(backup) }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(title(slot))
                                    Text(backup.created.formatted()).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text(text.localized("恢复课表", "Restore Schedule"))
                } footer: {
                    Text(text.localized("先预览，再确认替换。本机快照会随 App 删除，请定期导出备份。", "Review before replacing. Local snapshots are removed with the app. Export backups regularly."))
                }
            }
        }
        .navigationTitle(text.localized("数据与备份", "Data & Backups"))
        .sheet(isPresented: $creatingSemester) {
            SemesterEditorView(semester: nil) { semester in
                do { try store.createFirstSemester(semester) }
                catch { store.saveFailed = true }
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "CourseMate-" + Date().formatted(.iso8601.year().month().day())) { result in
            if case .failure(let error) = result { errorMessage = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: importFile.contentTypes) { result in
            readFile(result)
        }
        .sheet(item: $courseImport) { request in
            CourseImportSheet(request: request)
        }
        .alert(text.localized("已复制课程提取 Prompt", "Course Extraction Prompt Copied"), isPresented: $copiedPrompt) {
            Button(text.doneButton, role: .cancel) {}
        }
        .sheet(item: $preview) { item in
            NavigationStack {
                List {
                    Section {
                        Text(item.backup.created.formatted())
                        Text(summary(item.catalog))
                        ForEach(item.catalog.semesters) { semester in
                            let count = item.catalog.courses.filter { $0.semesterID == semester.id }.count
                            let events = item.catalog.events.filter { $0.semesterID == semester.id }.count
                            LabeledContent(semester.title, value: text.localized("\(count) 门课 · \(events) 个事件", "\(count) courses · \(events) events"))
                        }
                    }
                    Section {
                        Button(text.localized("确认替换课表", "Replace Schedule"), role: .destructive) {
                            preview = nil
                            attempt { try store.restore(item.backup) }
                        }
                    } footer: {
                        Text(text.localized("会替换所有学期和备份中的设置。替换前会保留当前课表的本机快照。", "Replaces all semesters and any included settings. Your current schedule will be saved locally first."))
                    }
                }
                .navigationTitle(text.localized("预览备份", "Review Backup"))
                .toolbar { Button(text.cancelButton) { preview = nil } }
            }
        }
        .alert(text.localized("操作失败", "Operation Failed"), isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button(text.doneButton) {} } message: { Text(errorMessage ?? "") }
    }

    private var courseImportSection: some View {
        Section {
            if let semester = store.selectedSemester {
                Picker(text.localized("导入学期", "Import Into"), selection: $store.selectedSemesterID) {
                    ForEach(store.catalog.semesters) { semester in
                        Text(semester.title).tag(Optional(semester.id))
                    }
                }
                Button {
                    importFile = .courses(semester)
                    importing = true
                } label: {
                    Label(text.localized("从 CSV 导入课程", "Import Courses from CSV"), systemImage: "square.and.arrow.down")
                }
                Button {
                    courseImport = CourseImportRequest(semester: semester, filePreview: nil)
                } label: {
                    Label(text.localized("粘贴 CSV 内容导入", "Paste CSV Content"), systemImage: "doc.text")
                }
            } else {
                Text(text.localized("请先在「课程」中创建学期，再导入课程。", "Create a semester in Courses before importing."))
                    .foregroundStyle(.secondary)
            }
            Button {
                UIPasteboard.general.string = CourseImportPrompt.timetableCSV
                copiedPrompt = true
            } label: {
                Label(text.localized("复制课程提取 Prompt", "Copy Course Extraction Prompt"), systemImage: "doc.on.doc")
            }
        } header: {
            Text(text.localized("课程导入", "Course Import"))
        } footer: {
            Text(text.localized("确认后只向所选学期添加新课程。可复制提示词，让 AI 将课表截图或 PDF 转成 CSV。", "Only new courses are added to the selected semester after confirmation. Use the prompt to convert a timetable image or PDF to CSV with AI."))
        }
    }

    private func readFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let bytes = try Data(contentsOf: url)
            switch importFile {
            case .backup:
                attempt { try review(CatalogBackup.decode(bytes)) }
            case .courses(let semester):
                guard let csv = String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .utf16) else {
                    errorMessage = text.localized("无法识别文件编码，请将 CSV 导出为 UTF-8 后重试。", "Save the CSV as UTF-8 and try again.")
                    return
                }
                let preview = CourseImportParser.parse(csv, semester: semester, existing: store.catalog.courses)
                courseImport = CourseImportRequest(semester: semester, filePreview: preview)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var explanation: String {
        switch store.state {
        case .missing: text.localized("尚未找到课表。如果刚刚更新，请先检查旧课表或备份。", "No schedule found. After an update, check your previous data or backups first.")
        case .damaged: text.localized("无法读取原课表。请先导出原始数据。", "Unable to read your schedule. Export the original data first.")
        case .snapshotFailed: text.localized("无法保存安全副本。请检查可用空间。", "Could not save a safety copy. Check your free space.")
        default: text.localized("暂时无法访问课表，请解锁设备或检查共享组权限。", "Unlock the device or check App Group access.")
        }
    }

    private func title(_ slot: CatalogSnapshots.Slot) -> String {
        switch slot {
        case .original: text.localized("首次升级快照", "Initial Snapshot")
        case .previous: text.localized("上次保存前", "Before Last Save")
        case .beforeRestore: text.localized("上次恢复前", "Before Last Restore")
        }
    }

    private func summary(_ catalog: CourseCatalog) -> String {
        text.localized("\(catalog.semesters.count) 个学期 · \(catalog.courses.count) 门课 · \(catalog.events.count) 个事件",
                       "\(catalog.semesters.count) semesters · \(catalog.courses.count) courses · \(catalog.events.count) events")
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch {
            errorMessage = text.localized("原课表已保留。请检查文件版本、完整性、关联记录和存储空间。", "Original schedule preserved. Check the file version, integrity, linked records and free space.")
        }
    }

    private func review(_ backup: CatalogBackup) throws {
        if let preferences = backup.preferences { _ = try AppSettings.validatedPreferences(preferences) }
        preview = RestorePreview(backup: backup, catalog: try backup.validatedCatalog())
    }

    private func export(_ bytes: Data) {
        document = BackupDocument(bytes)
        exporting = true
    }
}
