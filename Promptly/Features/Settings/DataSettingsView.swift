import GRDB
import OSLog
import SwiftUI
import UniformTypeIdentifiers

struct DataSettingsView: View {
    let promptRepo: PromptRepository
    let folderRepo: FolderRepository

    @State private var promptCount = 0
    @State private var folderCount = 0
    @State private var dbFileSize = ""
    @State private var isTransferring = false
    @State private var showingResetConfirmation = false
    @State private var pendingImportURL: URL?
    @State private var pendingRestoreRequest: BackupRestoreController.Request?
    @State private var restoreController = BackupRestoreController {
        try DatabaseManager.shared.stageRestore(from: $0)
    }
    @State private var storageExpanded = false
    @State private var showingImportDuplicateDialog = false
    @State private var statusMessage: String?
    @State private var transferFailed = false

    private let logger = Logger(subsystem: "Promptly", category: "DataSettings")

    var body: some View {
        Form {
            transferActions.disabled(isTransferring)
            if case let .failed(request, message) = restoreController.state {
                restoreFailure(request: request, message: message)
                    .disabled(isTransferring)
            }
            storageDetails
            Section("危险操作") {
                Button("清空提示词库…", role: .destructive) {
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
            "导入重复内容",
            isPresented: $showingImportDuplicateDialog,
            titleVisibility: .visible
        ) {
            Button("跳过重复内容") { importPrompts(duplicateHandling: .skip) }
            Button("替换重复内容", role: .destructive) { importPrompts(duplicateHandling: .replace) }
            Button("取消", role: .cancel) { pendingImportURL = nil }
        } message: {
            Text("选择“替换重复内容”会覆盖同 ID 的提示词和分类，无法撤销。其他内容会保留。")
        }
        .alert(item: dataAlertBinding) { item in
            switch item {
            case let .restore(request):
                Alert(
                    title: Text("恢复备份？"),
                    message: Text("重新启动后，“\(request.url.lastPathComponent)”将替换全部提示词、分类、草稿和资料库记录。"
                                  + "当前更改无法恢复，请先备份。"),
                    primaryButton: .destructive(Text("替换并恢复")) {
                        pendingRestoreRequest = nil
                        recordRestoreOutcome(restoreController.confirm(request))
                    },
                    secondaryButton: .cancel {
                        restoreController.cancel(request)
                        pendingRestoreRequest = nil
                    }
                )
            case .reset:
                Alert(
                    title: Text("清空提示词库？"),
                    message: Text("所有提示词、分类和草稿将永久删除，无法撤销。资料库记录会保留。请先备份。"),
                    primaryButton: .destructive(Text("清空")) {
                        showingResetConfirmation = false
                        resetData()
                    },
                    secondaryButton: .cancel { showingResetConfirmation = false }
                )
            }
        }
    }

    private var transferActions: some View {
        Section("导入与备份") {
            HStack {
                Label("提示词和分类", systemImage: "doc.on.doc")
                Spacer()
                HStack(spacing: 8) {
                    Button("导入…") { chooseImportPromptsFile() }
                        .accessibilityLabel("导入提示词")
                        .accessibilityIdentifier("settings.importPrompts")
                        .help("支持 JSON、CSV、Markdown 和纯文本文件。")
                    Button("导出…") { exportPrompts() }
                        .accessibilityLabel("导出提示词")
                        .accessibilityIdentifier("settings.exportPrompts")
                        .help("导出 JSON，保留分类和置顶顺序。")
                }
            }
            .accessibilityElement(children: .contain)
            HStack {
                Label("整库备份", systemImage: "externaldrive")
                    .help("包含提示词、分类、草稿和资料库记录。")
                Spacer()
                HStack(spacing: 8) {
                    Button("创建…") { exportBackup() }
                        .accessibilityLabel("创建完整备份")
                        .accessibilityIdentifier("settings.exportBackup")
                        .help("保存完整数据库，包含草稿和资料库记录。")
                    Button("恢复…") { importBackup() }
                        .accessibilityLabel("恢复完整备份")
                        .accessibilityIdentifier("settings.restoreBackup")
                }
            }
            .accessibilityElement(children: .contain)
            if let statusMessage {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if isTransferring {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: transferFailed ? "exclamationmark.circle" : "checkmark.circle")
                            .foregroundStyle(transferFailed ? Color.red : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    Text(statusMessage)
                        .font(.callout)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("settings.dataStatus")
                }
            }
        }
    }

    private var storageDetails: some View {
        Section {
            DisclosureGroup("存储信息", isExpanded: $storageExpanded) {
                LabeledContent("提示词", value: "\(promptCount)").monospacedDigit()
                LabeledContent("分类", value: "\(folderCount)").monospacedDigit()
                LabeledContent("文件大小", value: dbFileSize).monospacedDigit()
                Text(databasePath)
                    .font(.caption)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(databasePath)
                    .accessibilityLabel("数据库位置")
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
            Text("恢复失败：\(message)")
                .textSelection(.enabled)
                .accessibilityIdentifier("settings.restoreError")
            HStack {
                Button("重试恢复") { recordRestoreOutcome(restoreController.retry(request)) }
                    .help("重新尝试恢复“\(request.url.lastPathComponent)”。")
                    .accessibilityIdentifier("settings.retryRestore")
                Button("取消") { restoreController.cancel(request) }
            }
        }
    }

    private func recordRestoreOutcome(_ outcome: BackupRestoreController.Outcome) {
        switch outcome {
        case .ignored:
            break
        case .staged:
            transferFailed = false
            statusMessage = "备份已准备好，重新启动后生效"
        case .failed:
            statusMessage = nil
        }
    }

    // MARK: - Computed

    private var databasePath: String { promptRepo.databaseWriter.path }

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
                dbFileSize = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            }
        }
    }

    private func exportBackup() {
        guard !isTransferring else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.database]
        panel.nameFieldStringValue = "promptshelf-backup.sqlite"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        beginTransfer("正在备份…")
        Task {
            defer { isTransferring = false }
            do {
                try await DatabaseManager.shared.backup(to: url)
                statusMessage = "备份已导出"
            } catch {
                transferFailed = true
                logger.error("备份失败： \(error.localizedDescription)")
                statusMessage = "备份失败： \(error.localizedDescription)"
            }
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.database]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        statusMessage = nil
        pendingRestoreRequest = restoreController.select(url)
    }

    private func exportPrompts() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "promptshelf-export.json"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        beginTransfer("正在导出…")
        Task {
            defer { isTransferring = false }
            do {
                let service = ImportExportService(dbWriter: promptRepo.databaseWriter)
                let data = try await service.exportJSON()
                try await Task.detached {
                    try data.write(to: url, options: .atomic)
                }.value
                statusMessage = "导出完成"
            } catch {
                transferFailed = true
                statusMessage = "导出失败： \(error.localizedDescription)"
            }
        }
    }

    private func chooseImportPromptsFile() {
        let panel = NSOpenPanel()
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
        beginTransfer("正在导入…")
        Task {
            defer { isTransferring = false }
            do {
                let service = ImportExportService(dbWriter: promptRepo.databaseWriter)
                let data = try await Task.detached {
                    try Data(contentsOf: url)
                }.value
                let ext = url.pathExtension.lowercased()

                switch ext {
                case "json":
                    let result = try await service.importJSON(from: data, duplicateHandling: duplicateHandling)
                    statusMessage = "导入完成，新增 \(result.folders) 个分类、\(result.prompts) 条提示词"
                case "csv":
                    let count = try await service.importCSV(from: data)
                    statusMessage = "已导入 \(count) 条提示词"
                case "md", "txt":
                    guard let text = String(data: data, encoding: .utf8) else {
                        transferFailed = true
                        statusMessage = "导入失败：请使用 UTF-8 编码的文件。"
                        return
                    }
                    let name = url.deletingPathExtension().lastPathComponent
                    try await service.importPlainText(name: name, content: text)
                    statusMessage = "已导入 1 条提示词"
                default:
                    transferFailed = true
                    statusMessage = "不支持此文件类型"
                    return
                }
                loadStats()
            } catch {
                transferFailed = true
                statusMessage = "导入失败： \(error.localizedDescription)"
            }
        }
    }

    private func beginTransfer(_ message: String) {
        isTransferring = true
        transferFailed = false
        statusMessage = message
    }

    private func resetData() {
        guard !isTransferring else { return }
        beginTransfer("正在清空…")
        Task {
            defer { isTransferring = false }
            do {
                try await promptRepo.databaseWriter.write { db in
                    try db.execute(sql: "DELETE FROM workspace_drafts")
                    try db.execute(sql: "DELETE FROM prompts")
                    try db.execute(sql: "DELETE FROM folders")
                }
                NotificationCenter.default.post(name: Notification.Name("PromptShelf.LibraryReset"), object: nil)
                loadStats()
                statusMessage = "提示词库已清空"
            } catch {
                transferFailed = true
                statusMessage = "清空失败： \(error.localizedDescription)"
            }
        }
    }
}

private enum DataSettingsAlert: Identifiable {
    case reset
    case restore(BackupRestoreController.Request)

    var id: String {
        switch self {
        case .reset: "reset"
        case let .restore(request): "restore:\(request.id)"
        }
    }
}
