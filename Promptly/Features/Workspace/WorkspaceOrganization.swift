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
        case .invalidBatch: "请选择要移动的提示词和目标分类。"
        case .missingFolder: "目标分类已不存在。请重新选择。"
        case .staleSelection: "选中的提示词已被移动、删除或有未保存草稿。本次未移动任何条目。"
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
