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
    let title: String
    let message: String
    let allowsRetry: Bool

    var id: String { operation.rawValue }

    // swiftlint:disable:next function_body_length
    static func failed(_ operation: Operation, allowsRetry: Bool = true) -> UserFacingError {
        switch operation {
        case .deletePrompt:
            make(operation, "Prompt Wasn't Deleted", "Your prompt is still available. Try again.", allowsRetry)
        case .deleteFolder:
            make(
                operation,
                "Folder Wasn't Deleted",
                "The folder and its contents are unchanged. Try again.",
                allowsRetry
            )
        case .duplicatePrompt:
            make(operation, "Prompt Wasn't Duplicated", "Try duplicating the prompt again.", allowsRetry)
        case .movePrompt:
            make(
                operation,
                "Prompts Weren't Moved",
                "Your prompts remain in their original folder. Try again.",
                allowsRetry
            )
        case .savePrompt:
            make(operation, "Prompt Wasn't Saved", "Your changes haven't been saved. Try again.", allowsRetry)
        case .search:
            make(
                operation,
                "Search Unavailable",
                "Promptly couldn't refresh these results. Your previous results are still shown.",
                allowsRetry
            )
        case .observePrompts:
            make(
                operation,
                "Couldn't Refresh Prompts",
                "Your previous prompts are still shown. Try again.",
                allowsRetry
            )
        case .toggleFavorite:
            make(
                operation,
                "Favorite Wasn't Changed",
                "The prompt's favorite status is unchanged. Try again.",
                allowsRetry
            )
        case .launchAtLogin:
            make(
                operation,
                "Launch at Login Couldn’t Be Updated",
                "Review Login Items in System Settings, then try again.",
                allowsRetry
            )
        case .pasteWithoutAccessibility:
            make(
                operation,
                "Copied, but Not Pasted",
                "The prompt is on your clipboard. Grant Accessibility access in Settings to enable auto-paste.",
                allowsRetry
            )
        }
    }

    private static func make(
        _ operation: Operation,
        _ title: String,
        _ message: String,
        _ allowsRetry: Bool
    ) -> UserFacingError {
        UserFacingError(operation: operation, title: title, message: message, allowsRetry: allowsRetry)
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
        case .prompt: "Delete Prompt?"
        case .prompts: "Delete Prompts?"
        case .folder: "Delete Folder?"
        }
    }

    var message: String {
        switch self {
        case let .prompt(_, name):
            return "Delete “\(name)”? This cannot be undone."
        case let .prompts(targets):
            return "Delete \(targets.count) prompts? This cannot be undone."
        case let .folder(_, name, descendantFolderCount, affectedPromptCount):
            let folderSuffix = descendantFolderCount == 1 ? "" : "s"
            let promptSuffix = affectedPromptCount == 1 ? "" : "s"
            return "Delete “\(name)” and \(descendantFolderCount) descendant folder\(folderSuffix)? "
                + "The descendant folders are deleted and \(affectedPromptCount) affected prompt\(promptSuffix) "
                + "move to “No Folder”. This cannot be undone."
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
