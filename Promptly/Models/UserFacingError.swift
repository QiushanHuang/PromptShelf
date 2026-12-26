import Foundation

struct UserFacingError: Identifiable, Equatable {
    enum Operation: String, Equatable {
        case deletePrompt
        case deleteFolder
        case duplicatePrompt
        case movePrompt
        case savePrompt
        case search
        case observePrompts
        case toggleFavorite
        case launchAtLogin
        case pasteWithoutAccessibility
    }

    let operation: Operation
    let allowsRetry: Bool

    var id: String { operation.rawValue }

    static func failed(_ operation: Operation, allowsRetry: Bool = true) -> UserFacingError {
        UserFacingError(operation: operation, allowsRetry: allowsRetry)
    }

    var title: String {
        switch operation {
        case .deletePrompt: L10n.text("未能删除提示词", "Prompt Wasn't Deleted")
        case .deleteFolder: L10n.text("未能删除分类", "Folder Wasn't Deleted")
        case .duplicatePrompt: L10n.text("未能创建提示词副本", "Prompt Wasn't Duplicated")
        case .movePrompt: L10n.text("未能移动提示词", "Prompts Weren't Moved")
        case .savePrompt: L10n.text("未能保存提示词", "Prompt Wasn't Saved")
        case .search: L10n.text("搜索暂不可用", "Search Unavailable")
        case .observePrompts: L10n.text("无法刷新提示词", "Couldn't Refresh Prompts")
        case .toggleFavorite: L10n.text("未能更改置顶状态", "Couldn't Change Pin Status")
        case .launchAtLogin: L10n.text("登录启动设置失败", "Couldn’t Update Open at Login")
        case .pasteWithoutAccessibility: L10n.text("已复制，未能粘贴", "Copied, but Not Pasted")
        }
    }

    var message: String {
        switch operation {
        case .deletePrompt:
            L10n.text("提示词仍然可用，请重试。", "Your prompt is still available. Try again.")
        case .deleteFolder:
            L10n.text("分类及其内容未更改，请重试。", "The folder and its contents are unchanged. Try again.")
        case .duplicatePrompt:
            L10n.text("请重试创建提示词副本。", "Try duplicating the prompt again.")
        case .movePrompt:
            L10n.text("提示词仍在原分类中，请重试。", "Your prompts remain in their original folder. Try again.")
        case .savePrompt:
            L10n.text("更改尚未保存，请重试。", "Your changes haven't been saved. Try again.")
        case .search:
            L10n.text(
                "PromptShelf 无法刷新搜索结果，当前仍显示上次的结果。",
                "PromptShelf couldn't refresh these results. Your previous results are still shown."
            )
        case .observePrompts:
            L10n.text("当前仍显示上次的提示词，请重试。", "Your previous prompts are still shown. Try again.")
        case .toggleFavorite:
            L10n.text("提示词的置顶状态未更改，请重试。", "The prompt’s pin status is unchanged. Try again.")
        case .launchAtLogin:
            L10n.text(
                "请检查“系统设置”中的登录项权限，然后重试。",
                "Review Login Items in System Settings, then try again."
            )
        case .pasteWithoutAccessibility:
            L10n.text(
                "提示词已复制到剪贴板。请在“系统设置”中允许 PromptShelf 使用辅助功能，以启用自动粘贴。",
                "The prompt is on your clipboard. Allow Accessibility access in System Settings to enable auto-paste."
            )
        }
    }
}

enum PendingDeletion: Identifiable, Equatable {
    case prompt(id: String, name: String)
    case prompts(targets: [PromptDeletionTarget])
    case folder(id: String, name: String, descendantFolderCount: Int, affectedPromptCount: Int)

    var id: String {
        switch self {
        case let .prompt(id, _): "prompt:\(id)"
        case let .prompts(targets): "prompts:\(targets.map(\.id).joined(separator: ","))"
        case let .folder(id, _, _, _): "folder:\(id)"
        }
    }

    var title: String {
        switch self {
        case .prompt: L10n.text("删除提示词？", "Delete Prompt?")
        case .prompts: L10n.text("删除所选提示词？", "Delete Selected Prompts?")
        case .folder: L10n.text("删除分类？", "Delete Folder?")
        }
    }

    var message: String {
        switch self {
        case let .prompt(_, name):
            return L10n.text(
                "删除“\(name)”？此操作无法撤销。",
                "Delete “\(name)”? This cannot be undone."
            )
        case let .prompts(targets):
            let noun = targets.count == 1 ? "prompt" : "prompts"
            return L10n.text(
                "删除 \(targets.count) 条提示词？此操作无法撤销。",
                "Delete \(targets.count) \(noun)? This cannot be undone."
            )
        case let .folder(_, name, folders, prompts):
            let nested = folders == 1 ? "subfolder" : "subfolders"
            let contents = prompts == 1 ? "prompt" : "prompts"
            let zh = folders == 0 ? "删除“\(name)”？" : "删除“\(name)”及其 \(folders) 个子分类？"
            let en = folders == 0 ? "Delete “\(name)”?" : "Delete “\(name)” and its \(folders) \(nested)?"
            return L10n.text(
                zh + "\(prompts) 条提示词将移至“未分类”。此操作无法撤销。",
                en + " \(prompts) \(contents) will move to Unfiled. This cannot be undone."
            )
        }
    }
}

struct PromptDeletionTarget: Identifiable, Equatable {
    let id: String
    let name: String
}

struct FolderDeletionPreparation: Identifiable, Equatable {
    let id: String
    let name: String
}

struct FolderDeletionImpact: Equatable {
    let descendantFolderCount: Int
    let affectedPromptCount: Int
}
