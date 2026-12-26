import Foundation
import GRDB

struct WorkspacePrompt: Codable, Equatable {
    let id: String
    let title: String
    let body: String
    let folder: String
    let tags: String
    let pinned: Bool
    let updated: String

    func hasSameEditableFields(as other: Self) -> Bool {
        title == other.title && body == other.body && folder == other.folder && tags == other.tags
    }
}

extension WorkspacePrompt {
    init(_ prompt: Prompt) {
        id = prompt.id
        title = prompt.name
        body = prompt.content
        folder = prompt.folderId ?? ""
        tags = prompt.tags.joined(separator: ", ")
        pinned = prompt.isFavorite
        updated = prompt.updatedAt.ISO8601Format()
    }
}

struct WorkspaceFolder: Codable {
    let id: String
    let name: String
    let parent: String?

    init(_ folder: Folder) {
        id = folder.id
        name = folder.name
        parent = folder.parentId
    }
}

struct WorkspaceLibrary: Encodable {
    let folders: [WorkspaceFolder]
    let prompts: [WorkspacePrompt]
}

struct WorkspaceReference: Codable {
    let id: String
    let title: String
    let kind: String
    let summary: String
    let tags: [String]
    let note: String
    let prompt: String
    let links: [[String]]
    let steps: [String]
    let source: String
    let sourceAnchor: String
}

enum WorkspaceStoreError: LocalizedError {
    case invalidRecord
    case changedPrompt
    case unsupportedOperation

    var errorDescription: String? {
        switch self {
        case .invalidRecord:
            L10n.text("请检查名称、正文和分类。", "Check the name, content, and folder.")
        case .changedPrompt:
            L10n.text(
                "这条提示词已在其他窗口修改。草稿已保留，请核对最新内容后另存为新条目。",
                "This prompt changed in another window. Your draft is safe. "
                    + "Review the latest version, then save your draft as a new prompt."
            )
        case .unsupportedOperation:
            L10n.text("当前工作台不支持这项操作。", "This action is unavailable in the Workbench.")
        }
    }
}

@MainActor
final class WorkspaceStore {
    let writer: any DatabaseWriter

    init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    func library() async throws -> WorkspaceLibrary {
        try await writer.read { db in try Self.snapshot(db) }
    }

    // Build and encode on the GRDB reader, never on the UI actor.
    func libraryJSON() async throws -> String {
        try await writer.read { db in
            let data = try JSONEncoder().encode(Self.snapshot(db))
            guard let result = String(data: data, encoding: .utf8) else { throw WorkspaceStoreError.invalidRecord }
            return result
        }
    }

    nonisolated private static func snapshot(_ db: Database) throws -> WorkspaceLibrary {
        let folders = try Folder.order(Folder.Columns.sortOrder, Folder.Columns.name).fetchAll(db)
        let cursor = try Prompt.order(sql: Prompt.libraryOrderingSQL).fetchCursor(db)
        var prompts = [WorkspacePrompt]()
        while let row = try cursor.next() {
            prompts.append(WorkspacePrompt(row))
        }
        return WorkspaceLibrary(folders: folders.map(WorkspaceFolder.init), prompts: prompts)
    }

    func save(
        _ input: WorkspacePrompt,
        original: WorkspacePrompt?,
        syncPin: Bool = false
    ) async throws -> WorkspacePrompt {
        try await writer.write { db in
            if let original {
                guard original.id == input.id,
                      var current = try Prompt.fetchOne(db, key: input.id),
                      original.hasSameEditableFields(as: WorkspacePrompt(current)) else {
                    throw WorkspaceStoreError.changedPrompt
                }
                let pin = syncPin && original.pinned != input.pinned ? input.pinned : current.isFavorite
                try Self.apply(input, to: &current, in: db, pinned: pin)
                try current.update(db)
                if !syncPin { try Self.removeDraft(input.id, in: db) }
                return WorkspacePrompt(current)
            }
            var prompt = Prompt(id: input.id, name: "", content: "")
            try Self.apply(input, to: &prompt, in: db, pinned: input.pinned)
            try prompt.insert(db)
            try Self.removeDraft(input.id, in: db)
            return WorkspacePrompt(prompt)
        }
    }

    func importPrompts(_ inputs: [WorkspacePrompt]) async throws -> [WorkspacePrompt] {
        guard !inputs.isEmpty, inputs.count <= 5_000 else { throw WorkspaceStoreError.invalidRecord }
        return try await writer.write { db in
            try inputs.map { input in
                var prompt = Prompt(id: input.id, name: "", content: "")
                try Self.apply(input, to: &prompt, in: db, pinned: input.pinned)
                try prompt.insert(db)
                return WorkspacePrompt(prompt)
            }
        }
    }

    func saveFolder(id: String?, name: String, parent: String?) async throws -> WorkspaceFolder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw WorkspaceStoreError.invalidRecord }
        return try await writer.write { db in
            var folder = Folder(name: trimmed, parentId: parent)
            if let id {
                guard let existing = try Folder.fetchOne(db, key: id) else {
                    throw PromptRepositoryError.notFound(id: id)
                }
                folder = existing
            }
            let siblings = Folder.filter(Folder.Columns.parentId == parent)
            let duplicate = siblings.filter(Folder.Columns.name == trimmed && Folder.Columns.id != folder.id)
            guard try duplicate.fetchCount(db) == 0 else { throw WorkspaceStoreError.invalidRecord }
            if id == nil || folder.parentId != parent {
                folder.sortOrder = (try Int.fetchOne(db, siblings.select(max(Folder.Columns.sortOrder))) ?? 0) + 1
            }
            folder.name = trimmed
            folder.parentId = parent
            try FolderHierarchy.validate(folder, in: db)
            folder.updatedAt = try db.transactionDate
            try folder.save(db)
            return WorkspaceFolder(folder)
        }
    }

    func seedReferences(_ seeds: [WorkspaceReference]) async throws {
        try await writer.write { db in
            for seed in seeds {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO workspace_references (id, payload) VALUES (?, ?)",
                    arguments: [seed.id, try Self.encodeReference(seed)]
                )
            }
        }
    }

    func references() async throws -> [WorkspaceReference] {
        try await writer.read { db in
            let payloads = try String.fetchAll(db, sql: "SELECT payload FROM workspace_references ORDER BY rowid")
            return try payloads.map { try JSONDecoder().decode(WorkspaceReference.self, from: Data($0.utf8)) }
        }
    }

    func saveReference(_ entry: WorkspaceReference) async throws {
        guard !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw WorkspaceStoreError.invalidRecord
        }
        try await writer.write { db in
            try db.execute(sql: """
                INSERT INTO workspace_references (id, payload) VALUES (?, ?)
                ON CONFLICT(id) DO UPDATE SET payload = excluded.payload
                """, arguments: [entry.id, try Self.encodeReference(entry)])
        }
    }

    nonisolated private static func encodeReference(_ value: WorkspaceReference) throws -> String {
        guard let json = String(bytes: try JSONEncoder().encode(value), encoding: .utf8)
        else { throw WorkspaceStoreError.invalidRecord }
        return json
    }

    nonisolated private static func apply(
        _ input: WorkspacePrompt, to prompt: inout Prompt, in db: Database, pinned: Bool
    ) throws {
        let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = input.folder.isEmpty ? nil : input.folder
        guard !title.isEmpty, !input.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              try folder.map({ try Folder.exists(db, key: $0) }) ?? true else {
            throw WorkspaceStoreError.invalidRecord
        }
        prompt.name = title
        prompt.content = input.body
        prompt.folderId = folder
        prompt.tags = input.tags.split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if pinned && !prompt.isFavorite {
            prompt.pinOrder = try PromptPinOrdering.nextRank(in: db)
        } else if !pinned {
            prompt.pinOrder = nil
        }
        prompt.isFavorite = pinned
        prompt.updatedAt = try db.transactionDate
    }
}
