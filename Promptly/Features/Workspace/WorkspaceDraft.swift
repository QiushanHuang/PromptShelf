import Foundation
import GRDB

struct WorkspaceDraft: Codable {
    let original: WorkspacePrompt
    let edited: WorkspacePrompt
}

extension WorkspaceStore {
    func drafts() async throws -> [WorkspaceDraft] {
        try await writer.read { db in
            try Data.fetchAll(db, sql: "SELECT payload FROM workspace_drafts ORDER BY rowid")
                .map { try JSONDecoder().decode(WorkspaceDraft.self, from: $0) }
        }
    }

    func keepDraft(_ draft: WorkspaceDraft) async throws {
        guard draft.edited.id == draft.original.id, !draft.edited.id.isEmpty else {
            throw WorkspaceStoreError.invalidRecord
        }
        try await writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO workspace_drafts (id, payload) VALUES (?, ?)
                ON CONFLICT(id) DO UPDATE SET payload = excluded.payload
                """,
                arguments: [draft.edited.id, try JSONEncoder().encode(draft)]
            )
        }
    }

    func discardDraft(_ id: String) async throws {
        try await writer.write { db in try Self.removeDraft(id, in: db) }
    }

    func deletePrompt(_ original: WorkspacePrompt) async throws {
        try await writer.write { db in
            guard let current = try Prompt.fetchOne(db, key: original.id),
                  original.hasSameEditableFields(as: WorkspacePrompt(current)) else {
                throw WorkspaceStoreError.changedPrompt
            }
            _ = try current.delete(db)
            try Self.removeDraft(original.id, in: db)
        }
    }

    nonisolated static func removeDraft(_ id: String, in db: Database) throws {
        try db.execute(sql: "DELETE FROM workspace_drafts WHERE id = ?", arguments: [id])
    }
}
