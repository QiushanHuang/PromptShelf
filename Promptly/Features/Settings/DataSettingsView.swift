import GRDB
import OSLog
import SwiftUI
import UniformTypeIdentifiers

struct DataSettingsView: View {
    let promptRepo: PromptRepository
    let folderRepo: FolderRepository

    @State private var promptCount = 0
    @State private var folderCount = 0
    @State private var dbFileSize: Int64?
    @State private var showingResetConfirmation = false
    @State private var pendingImportURL: URL?
    @State private var pendingRestoreRequest: BackupRestoreController.Request?
    @State private var restoreController = BackupRestoreController {
        try DatabaseManager.shared.stageRestore(from: $0)
    }
    @State private var storageExpanded = false
    @State private var showingImportDuplicateDialog = false
    @State private var transfer: DataTransferStatus?

    private var isTransferring: Bool { transfer?.isRunning ?? false }

    private let logger = Logger(subsystem: "Promptly", category: "DataSettings")

    var body: some View {
        Form {
            transferActions.disabled(isTransferring)
            if let failure = restoreController.failure {
                restoreFailure(request: failure.request, message: failure.message)
                    .disabled(isTransferring)
            }
            storageDetails
            Section(L10n.text("危险操作", "Destructive Actions")) {
                Button(L10n.text("清空提示词库…", "Clear Prompt Library…"), role: .destructive) {
                    showingResetConfirmation = true
                }
                .accessibilityIdentifier("settings.resetLibrary")
                .disabled(isTransferring)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(8)
        .onAppear {
            loadStats()
        }
        .confirmationDialog(
            L10n.text("导入重复内容", "Import Duplicate Items"),
            isPresented: $showingImportDuplicateDialog,
            titleVisibility: .visible
        ) {
            Button(L10n.text("跳过重复内容", "Skip Duplicates")) { importPrompts(duplicateHandling: .skip) }
            Button(L10n.text("替换重复内容", "Replace Duplicates"), role: .destructive) {
                importPrompts(duplicateHandling: .replace)
            }
            Button(L10n.text("取消", "Cancel"), role: .cancel) { pendingImportURL = nil }
        } message: {
            Text(DataSettingsAlert.duplicateWarning)
        }
        .alert(item: dataAlertBinding) { item in
            switch item {
            case let .restore(request):
                Alert(
                    title: Text(L10n.text("恢复备份？", "Restore Backup?")),
                    message: Text(item.warning),
                    primaryButton: .destructive(Text(L10n.text("替换并恢复", "Replace and Restore"))) {
                        pendingRestoreRequest = nil
                        recordRestoreOutcome(restoreController.confirm(request))
                    },
                    secondaryButton: .cancel(Text(L10n.text("取消", "Cancel"))) {
                        restoreController.cancel(request)
                        pendingRestoreRequest = nil
                    }
                )
            case .reset:
                Alert(
                    title: Text(L10n.text("清空提示词库？", "Clear Prompt Library?")),
                    message: Text(item.warning),
                    primaryButton: .destructive(Text(L10n.text("清空", "Clear Library"))) {
                        showingResetConfirmation = false
                        resetData()
                    },
                    secondaryButton: .cancel(Text(L10n.text("取消", "Cancel"))) { showingResetConfirmation = false }
                )
            }
        }
    }

    private var transferActions: some View {
        Section(L10n.text("导入与备份", "Import & Backup")) {
            HStack {
                Label(L10n.text("提示词和分类", "Prompts and Folders"), systemImage: "doc.on.doc")
                Spacer()
                HStack(spacing: 8) {
                    Button(L10n.text("导入…", "Import…")) { chooseImportPromptsFile() }
                        .accessibilityLabel(L10n.text("导入提示词", "Import prompts"))
                        .accessibilityIdentifier("settings.importPrompts")
                        .help(L10n.text(
                            "支持 JSON、CSV、Markdown 和纯文本文件。",
                            "Import JSON, CSV, Markdown, or plain text files."
                        ))
                    Button(L10n.text("导出…", "Export…")) { exportPrompts() }
                        .accessibilityLabel(L10n.text("导出提示词", "Export prompts"))
                        .accessibilityIdentifier("settings.exportPrompts")
                        .help(L10n.text("导出 JSON，保留分类和置顶顺序。", "Export JSON with folders and pin order preserved."))
                }
            }
            .accessibilityElement(children: .contain)
            HStack {
                Label(L10n.text("整库备份", "Full Backup"), systemImage: "externaldrive")
                    .help(L10n.text(
                        "包含提示词、分类、草稿和资料库记录。",
                        "Includes prompts, folders, drafts, and all entries in References."
                    ))
                Spacer()
                HStack(spacing: 8) {
                    Button(L10n.text("创建…", "Create…")) { exportBackup() }
                        .accessibilityLabel(L10n.text("创建完整备份", "Create a full backup"))
                        .accessibilityIdentifier("settings.exportBackup")
                        .help(L10n.text(
                            "保存完整数据库，包含草稿和资料库记录。",
                            "Save the entire database, including drafts and entries in References."
                        ))
                    Button(L10n.text("恢复…", "Restore…")) { importBackup() }
                        .accessibilityLabel(L10n.text("恢复完整备份", "Restore a full backup"))
                        .accessibilityIdentifier("settings.restoreBackup")
                }
            }
            .accessibilityElement(children: .contain)
            if let transfer {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if isTransferring {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: transfer.isFailure ? "exclamationmark.circle" : "checkmark.circle")
                            .foregroundStyle(transfer.isFailure ? Color.red : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    Text(transfer.message)
                        .font(.callout)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("settings.dataStatus")
                }
            }
        }
    }

    private var storageDetails: some View {
        Section {
            DisclosureGroup(L10n.text("存储信息", "Storage Details"), isExpanded: $storageExpanded) {
                LabeledContent(L10n.text("提示词", "Prompts"), value: "\(promptCount)").monospacedDigit()
                LabeledContent(L10n.text("分类", "Folders"), value: "\(folderCount)").monospacedDigit()
                LabeledContent(L10n.text("文件大小", "File size"), value: formattedFileSize).monospacedDigit()
                Text(databasePath)
                    .font(.caption)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(databasePath)
                    .accessibilityLabel(L10n.text("数据库位置", "Database location"))
                    .accessibilityValue(databasePath)
                    .padding(.top, 6)
            }
            .accessibilityIdentifier("settings.storageDetails")
            .onChange(of: storageExpanded) {
                if storageExpanded { loadStats() }
            }
        }
    }

    private func restoreFailure(request: BackupRestoreController.Request, message: String) -> some View {
        Section {
            Text(L10n.text("恢复失败。\(message)", "Restore failed. \(message)"))
                .textSelection(.enabled)
                .accessibilityIdentifier("settings.restoreError")
            HStack {
                Button(L10n.text("重试恢复", "Retry Restore")) { recordRestoreOutcome(restoreController.retry(request)) }
                    .help(L10n.text(
                        "重新尝试恢复“\(request.url.lastPathComponent)”。",
                        "Try restoring “\(request.url.lastPathComponent)” again."
                    ))
                    .accessibilityIdentifier("settings.retryRestore")
                Button(L10n.text("取消", "Cancel")) { restoreController.cancel(request) }
            }
        }
    }

    private func recordRestoreOutcome(_ outcome: BackupRestoreController.Outcome) {
        switch outcome {
        case .ignored:
            break
        case .staged:
            transfer = .backupStaged
        case .failed:
            transfer = nil
        }
    }

    // MARK: - Computed

    private var databasePath: String { promptRepo.databaseWriter.path }

    private var formattedFileSize: String {
        guard let dbFileSize else { return "—" }
        return dbFileSize.formatted(.byteCount(style: .file).locale(L10n.locale))
    }

    private var dataAlertBinding: Binding<DataSettingsAlert?> {
        Binding {
            if let pendingRestoreRequest { return .restore(pendingRestoreRequest) }
            if showingResetConfirmation {
                return .reset
            }
            return nil
        } set: { newValue in
            guard newValue == nil else { return }
            if pendingRestoreRequest != nil {
                // The alert may dismiss before its button action. The controller retains
                // the offered request until an explicit confirm/cancel resolves it.
                pendingRestoreRequest = nil
            } else if showingResetConfirmation {
                showingResetConfirmation = false
            }
        }
    }
}

private extension DataSettingsView {
    private func loadStats() {
        Task {
            promptCount = (try? await promptRepo.count()) ?? 0
            folderCount = (try? await folderRepo.count()) ?? 0

            let url = URL(fileURLWithPath: databasePath)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? Int64 {
                dbFileSize = size
            }
        }
    }

    private func exportBackup() {
        guard !isTransferring else { return }
        let panel = NSSavePanel()
        panel.title = L10n.text("创建完整备份", "Create Full Backup")
        panel.prompt = L10n.text("保存", "Save")
        panel.allowedContentTypes = [.database]
        panel.nameFieldStringValue = "promptshelf-backup.sqlite"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        transfer = .running(.backup)
        Task {
            do {
                try await DatabaseManager.shared.backup(to: url)
                transfer = .backupExported
            } catch {
                logger.error("备份失败： \(error.localizedDescription)")
                transfer = .failed(.backup, error)
            }
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.title = L10n.text("选择要恢复的备份", "Choose a Backup to Restore")
        panel.prompt = L10n.text("选择", "Choose")
        panel.allowedContentTypes = [.database]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        transfer = nil
        pendingRestoreRequest = restoreController.select(url)
    }

    private func exportPrompts() {
        let panel = NSSavePanel()
        panel.title = L10n.text("导出提示词和分类", "Export Prompts and Folders")
        panel.prompt = L10n.text("导出", "Export")
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "promptshelf-export.json"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        transfer = .running(.export)
        Task {
            do {
                let service = ImportExportService(dbWriter: promptRepo.databaseWriter)
                let data = try await service.exportJSON()
                try await Task.detached {
                    try data.write(to: url, options: .atomic)
                }.value
                transfer = .exported
            } catch {
                transfer = .failed(.export, error)
            }
        }
    }

    private func chooseImportPromptsFile() {
        let panel = NSOpenPanel()
        panel.title = L10n.text("导入提示词", "Import Prompts")
        panel.prompt = L10n.text("导入", "Import")
        panel.allowedContentTypes = [
            .json,
            .commaSeparatedText,
            .plainText,
            UTType(filenameExtension: "md") ?? .plainText
        ]
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingImportURL = url
        if url.pathExtension.lowercased() == "json" {
            showingImportDuplicateDialog = true
        } else {
            importPrompts(duplicateHandling: .skip)
        }
    }

    private func importPrompts(duplicateHandling: ImportExportService.DuplicateHandling) {
        guard let url = pendingImportURL, !isTransferring else { return }
        pendingImportURL = nil
        transfer = .running(.importPrompts)
        Task {
            do {
                let service = ImportExportService(dbWriter: promptRepo.databaseWriter)
                let data = try await Task.detached {
                    try Data(contentsOf: url)
                }.value
                let ext = url.pathExtension.lowercased()

                switch ext {
                case "json":
                    let result = try await service.importJSON(from: data, duplicateHandling: duplicateHandling)
                    transfer = .added(folders: result.folders, prompts: result.prompts)
                case "csv":
                    let count = try await service.importCSV(from: data)
                    transfer = .imported(count)
                case "md", "txt":
                    guard let text = String(data: data, encoding: .utf8) else {
                        throw ImportExportService.ImportError.invalidTextEncoding
                    }
                    let name = url.deletingPathExtension().lastPathComponent
                    try await service.importPlainText(name: name, content: text)
                    transfer = .imported(1)
                default:
                    throw ImportExportService.ImportError.unsupportedFileType
                }
                loadStats()
            } catch {
                transfer = .failed(.importPrompts, error)
            }
        }
    }

    private func resetData() {
        guard !isTransferring else { return }
        transfer = .running(.reset)
        Task {
            do {
                try await promptRepo.databaseWriter.write { db in
                    try db.execute(sql: "DELETE FROM workspace_drafts")
                    try db.execute(sql: "DELETE FROM prompts")
                    try db.execute(sql: "DELETE FROM folders")
                }
                NotificationCenter.default.post(name: Notification.Name("PromptShelf.LibraryReset"), object: nil)
                loadStats()
                transfer = .cleared
            } catch {
                transfer = .failed(.reset, error)
            }
        }
    }
}

enum DataSettingsAlert: Identifiable {
    case reset
    case restore(BackupRestoreController.Request)

    var id: String {
        switch self {
        case .reset: "reset"
        case let .restore(request): "restore:\(request.id)"
        }
    }

    static var duplicateWarning: String {
        L10n.text(
            "选择“替换重复内容”会覆盖同 ID 的提示词和分类，无法撤销。其他内容会保留。",
            "Replace Duplicates overwrites prompts and folders with matching IDs. "
                + "This cannot be undone. Other items are preserved."
        )
    }

    var warning: String {
        switch self {
        case let .restore(request):
            let name = request.url.lastPathComponent
            return L10n.text(
                "重新启动后，“\(name)”将替换全部提示词、分类、草稿和资料库记录。当前更改无法恢复，请先备份。",
                "When PromptShelf restarts, “\(name)” will replace all prompts, folders, drafts, "
                    + "and entries in References. Your current changes will be lost. Make a backup first."
            )
        case .reset:
            return L10n.text(
                "所有提示词、分类和草稿将永久删除，无法撤销。资料库记录会保留。请先备份。",
                "All prompts, folders, and drafts will be permanently deleted. This cannot be undone. "
                    + "Entries in References will be kept. Make a backup first."
            )
        }
    }
}
