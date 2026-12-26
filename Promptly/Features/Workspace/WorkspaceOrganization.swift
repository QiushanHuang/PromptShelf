import Foundation
import GRDB

/// The same preconditions apply to a move and its inverse. Neither action
/// replaces prompt text or drops a draft written from another window.
struct WorkspaceMove: Codable, Equatable {
    let id: String
    let from: String
    let to: String
}

enum WorkspaceMoveError: LocalizedError {
    case invalidBatch, missingFolder, staleSelection

    var errorDescription: String? {
        switch self {
        case .invalidBatch:
            L10n.text(
                "请选择要移动的提示词和目标分类。",
                "Select the prompts to move and choose a destination folder."
            )
        case .missingFolder:
            L10n.text(
                "目标分类已不存在。请重新选择。",
                "The destination folder no longer exists. Choose another folder."
            )
        case .staleSelection:
            L10n.text(
                "选中的提示词已被移动、删除或有未保存草稿。本次未移动任何条目。",
                "A selected prompt was moved or deleted, or has an unsaved draft. No items were moved."
            )
        }
    }
}

extension WorkspaceStore {
    func move(_ edits: [WorkspaceMove]) async throws {
        guard !edits.isEmpty, Set(edits.map(\.id)).count == edits.count,
              edits.allSatisfy({ !$0.id.isEmpty && $0.from != $0.to }) else {
            throw WorkspaceMoveError.invalidBatch
        }
        try await writer.write { db in
            let destinations = Set(edits.map(\.to)).subtracting([""])
            for id in destinations where try !Folder.exists(db, key: id) { throw WorkspaceMoveError.missingFolder }
            let statement = try db.makeStatement(sql: """
                UPDATE prompts SET folderId = ?
                WHERE id = ? AND folderId IS ?
                AND NOT EXISTS (SELECT 1 FROM workspace_drafts WHERE id = prompts.id)
                """)
            for edit in edits {
                let target: String? = edit.to.isEmpty ? nil : edit.to
                let source: String? = edit.from.isEmpty ? nil : edit.from
                try statement.execute(arguments: [target, edit.id, source])
                guard db.changesCount == 1 else { throw WorkspaceMoveError.staleSelection }
            }
        }
    }
}
