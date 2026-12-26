import Foundation

/// Store the result of the operation so a language change never needs to repeat it.
enum DataTransferStatus {
    enum Operation { case backup, export, importPrompts, reset }

    case running(Operation)
    case failed(Operation, Error)
    case backupExported
    case backupStaged
    case exported
    case added(folders: Int, prompts: Int)
    case imported(Int)
    case cleared

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    var message: String {
        switch self {
        case .running(.backup): return L10n.text("正在备份…", "Backing up…")
        case .running(.export): return L10n.text("正在导出…", "Exporting…")
        case .running(.importPrompts): return L10n.text("正在导入…", "Importing…")
        case .running(.reset): return L10n.text("正在清空…", "Clearing the prompt library…")
        case let .failed(operation, error): return Self.failureMessage(for: operation, error: error)
        case .backupExported: return L10n.text("备份已导出", "Backup exported.")
        case .backupStaged:
            return L10n.text(
                "备份已准备好，重新启动后生效。",
                "Restart PromptShelf to finish restoring the backup."
            )
        case .exported: return L10n.text("导出完成", "Export complete.")
        case let .added(folders, prompts):
            let folderNoun = folders == 1 ? "folder" : "folders"
            let promptNoun = prompts == 1 ? "prompt" : "prompts"
            return L10n.text(
                "导入完成，新增 \(folders) 个分类、\(prompts) 条提示词。",
                "Import complete. Added \(folders) \(folderNoun) and \(prompts) \(promptNoun)."
            )
        case let .imported(count):
            return L10n.text("已导入 \(count) 条提示词。", "Imported \(count) \(count == 1 ? "prompt" : "prompts").")
        case .cleared: return L10n.text("提示词库已清空", "Prompt library cleared.")
        }
    }

    private static func failureMessage(for operation: Operation, error: Error) -> String {
        let reason = error.localizedDescription
        switch operation {
        case .backup: return L10n.text("备份失败。\(reason)", "Backup failed. \(reason)")
        case .export: return L10n.text("导出失败。\(reason)", "Export failed. \(reason)")
        case .importPrompts where error is DecodingError:
            return L10n.text(
                "导入失败。请选择从 PromptShelf 导出的有效 JSON 文件。",
                "Import failed. Choose a valid JSON file exported from PromptShelf."
            )
        case .importPrompts: return L10n.text("导入失败。\(reason)", "Import failed. \(reason)")
        case .reset: return L10n.text("清空失败。\(reason)", "Couldn’t clear the prompt library. \(reason)")
        }
    }
}
