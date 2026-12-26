import Foundation
import GRDB
import OSLog

enum PromptRepositoryError: LocalizedError, Equatable {
    case notFound(id: String)

    var errorDescription: String? {
        L10n.text("找不到此条目，可能已被删除。", "This item couldn’t be found. It may have been deleted.")
    }
}

@MainActor
final class PromptRepository: ObservableObject {
    private let dbWriter: any DatabaseWriter
    var databaseWriter: any DatabaseWriter { dbWriter }
    private let logger = Logger(subsystem: "Promptly", category: "PromptRepository")

    init(dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter) {
        self.dbWriter = dbWriter
    }

    func fetchAll() async throws -> [Prompt] {
        try await dbWriter.read { db in
            try Prompt
                .order(Prompt.Columns.updatedAt.desc)
                .fetchAll(db)
        }
    }

    func fetch(id: String) async throws -> Prompt? {
        try await dbWriter.read { db in
            try Prompt
                .filter(Prompt.Columns.id == id)
                .fetchOne(db)
        }
    }

    func fetchFavorites() async throws -> [Prompt] {
        try await dbWriter.read { db in
            try Prompt
                .filter(Prompt.Columns.isFavorite == true)
                .order(sql: Prompt.pinOrderingSQL)
                .fetchAll(db)
        }
    }

    func fetchRecent(limit: Int = 10) async throws -> [Prompt] {
        try await dbWriter.read { db in
            try Prompt
                .order(Prompt.Columns.lastUsedAt.desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func fetchByFolder(_ folderId: String) async throws -> [Prompt] {
        try await dbWriter.read { db in
            try Prompt
                .filter(Prompt.Columns.folderId == folderId)
                .order(Prompt.Columns.name.asc)
                .fetchAll(db)
        }
    }

    func fetchUncategorized() async throws -> [Prompt] {
        try await dbWriter.read { db in
            try Prompt
                .filter(Prompt.Columns.folderId == nil)
                .order(Prompt.Columns.name.asc)
                .fetchAll(db)
        }
    }

    @discardableResult
    func create(
        name: String,
        content: String,
        folderId: String? = nil,
        tags: [String] = []
    ) async throws -> Prompt {
        let prompt = try await dbWriter.write { db -> Prompt in
            var prompt = Prompt(
                name: name,
                content: content,
                folderId: folderId,
                tags: tags
            )
            try prompt.insert(db)
            return prompt
        }
        logger.info("Created prompt: \(prompt.id)")
        return prompt
    }

    func update(_ prompt: Prompt) async throws {
        try await dbWriter.write { db in
            guard let current = try Prompt.fetchOne(db, key: prompt.id) else {
                throw PromptRepositoryError.notFound(id: prompt.id)
            }
            var updated = prompt
            updated.pinOrder = updated.isFavorite
                ? (current.isFavorite ? current.pinOrder : try PromptPinOrdering.nextRank(in: db))
                : nil
            updated.updatedAt = Date()
            try updated.update(db)
        }
    }

    func delete(_ prompt: Prompt) async throws {
        _ = try await dbWriter.write { db in
            try prompt.delete(db)
        }
    }

    func delete(ids: [String]) async throws {
        try await dbWriter.write { db in
            _ = try Prompt
                .filter(ids.contains(Prompt.Columns.id))
                .deleteAll(db)
        }
    }

    func toggleFavorite(id: String) async throws {
        try await dbWriter.write { db in
            guard var prompt = try Prompt.fetchOne(db, key: id) else {
                throw PromptRepositoryError.notFound(id: id)
            }
            prompt.isFavorite.toggle()
            prompt.pinOrder = prompt.isFavorite ? try PromptPinOrdering.nextRank(in: db) : nil
            prompt.updatedAt = try db.transactionDate
            try prompt.update(db)
        }
    }

    /// Moves a pinned item one place; endpoints and an unpinned item are no-ops.
    func movePinned(id: String, direction: Int) async throws {
        guard direction == -1 || direction == 1 else { return }
        try await dbWriter.write { db in
            guard try Prompt.fetchOne(db, key: id) != nil else {
                throw PromptRepositoryError.notFound(id: id)
            }
            var pins = try Prompt
                .filter(Prompt.Columns.isFavorite == true)
                .order(sql: Prompt.pinOrderingSQL)
                .fetchAll(db)
            guard let index = pins.firstIndex(where: { $0.id == id }),
                  pins.indices.contains(index + direction) else { return }
            pins.swapAt(index, index + direction)
            for (rank, pin) in pins.enumerated() {
                try db.execute(sql: "UPDATE prompts SET pinOrder = ? WHERE id = ?", arguments: [rank, pin.id])
            }
        }
    }

    /// Usage is not an edit. Keep the document's timestamp and position in
    /// "最近编辑" intact when copying through any of the three entry points.
    func incrementUseCount(id: String) async throws {
        try await dbWriter.write { db in
            let timestamp = try db.transactionDate
            try db.execute(
                sql: """
                    UPDATE prompts
                    SET useCount = useCount + 1, lastUsedAt = ?
                    WHERE id = ?
                    """,
                arguments: [timestamp, id]
            )
            guard db.changesCount == 1 else {
                throw PromptRepositoryError.notFound(id: id)
            }
        }
    }

    func move(promptIds: [String], toFolder folderId: String?) async throws {
        try await dbWriter.write { db in
            _ = try Prompt
                .filter(promptIds.contains(Prompt.Columns.id))
                .updateAll(db, Prompt.Columns.folderId.set(to: folderId))
        }
    }

    func duplicate(_ prompt: Prompt) async throws -> Prompt {
        try await dbWriter.write { db in
            var copy = Prompt(
                name: prompt.name + L10n.text("（副本）", " (Copy)"),
                content: prompt.content,
                folderId: prompt.folderId,
                tags: prompt.tags
            )
            try copy.insert(db)
            return copy
        }
    }

    func count() async throws -> Int {
        try await dbWriter.read { db in
            try Prompt.fetchCount(db)
        }
    }
}
