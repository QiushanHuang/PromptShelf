import Foundation
import GRDB
import OSLog

@MainActor
final class FolderRepository: ObservableObject {
    private let dbWriter: any DatabaseWriter
    private let logger = Logger(subsystem: "Promptly", category: "FolderRepository")

    init(dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter) {
        self.dbWriter = dbWriter
    }

    func fetchAll() async throws -> [Folder] {
        try await dbWriter.read { db in
            try Folder
                .order(Folder.Columns.sortOrder.asc, Folder.Columns.name.asc)
                .fetchAll(db)
        }
    }

    func fetch(id: String) async throws -> Folder? {
        try await dbWriter.read { db in
            try Folder
                .filter(Folder.Columns.id == id)
                .fetchOne(db)
        }
    }

    func fetchRootFolders() async throws -> [Folder] {
        try await dbWriter.read { db in
            try Folder
                .filter(Folder.Columns.parentId == nil)
                .order(Folder.Columns.sortOrder.asc, Folder.Columns.name.asc)
                .fetchAll(db)
        }
    }

    func fetchChildren(of folderId: String) async throws -> [Folder] {
        try await dbWriter.read { db in
            try Folder
                .filter(Folder.Columns.parentId == folderId)
                .order(Folder.Columns.sortOrder.asc, Folder.Columns.name.asc)
                .fetchAll(db)
        }
    }

    @discardableResult
    func create(name: String, parentId: String? = nil, color: String? = nil) async throws -> Folder {
        let folder = try await dbWriter.write { db -> Folder in
            var folder = Folder(name: name, parentId: parentId, color: color)
            try FolderHierarchy.validate(folder, in: db)
            let maxOrder = try Int.fetchOne(
                db,
                Folder.select(max(Folder.Columns.sortOrder))
                    .filter(Folder.Columns.parentId == parentId)
            ) ?? 0
            folder.sortOrder = maxOrder + 1
            try folder.insert(db)
            return folder
        }
        logger.info("Created folder: \(folder.id)")
        return folder
    }

    func update(_ folder: Folder) async throws {
        try await dbWriter.write { db in
            try FolderHierarchy.validate(folder, in: db)
            var updated = folder
            updated.updatedAt = Date()
            try updated.update(db)
        }
    }

    func delete(_ folder: Folder) async throws {
        _ = try await dbWriter.write { db in
            try folder.delete(db)
        }
    }

    func reorder(ids: [String]) async throws {
        try await dbWriter.write { db in try Self.updateOrder(ids: ids, in: db) }
    }

    func moveAmongSiblings(id: String, by offset: Int) async throws {
        try await dbWriter.write { db in
            guard let folder = try Folder.fetchOne(db, key: id) else {
                throw PromptRepositoryError.notFound(id: id)
            }
            var siblings = try Folder
                .filter(Folder.Columns.parentId == folder.parentId)
                .order(Folder.Columns.sortOrder, Folder.Columns.name, Folder.Columns.id)
                .fetchAll(db)
            guard let index = siblings.firstIndex(where: { $0.id == id }),
                  siblings.indices.contains(index + offset) else { return }
            siblings.swapAt(index, index + offset)
            try Self.updateOrder(ids: siblings.map(\.id), in: db)
        }
    }

    nonisolated private static func updateOrder(ids: [String], in db: Database) throws {
        for (index, folderId) in ids.enumerated() {
            try Folder
                .filter(Folder.Columns.id == folderId)
                .updateAll(db, Folder.Columns.sortOrder.set(to: index))
        }
    }

    func promptCount(for folderId: String) async throws -> Int {
        try await dbWriter.read { db in
            try Prompt
                .filter(Prompt.Columns.folderId == folderId)
                .fetchCount(db)
        }
    }

    func count() async throws -> Int {
        try await dbWriter.read { db in
            try Folder.fetchCount(db)
        }
    }
}
