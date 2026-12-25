import Foundation
import GRDB

final class SearchEngine {
    private let dbWriter: any DatabaseWriter

    init(dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter) {
        self.dbWriter = dbWriter
    }

    func search(query: String, limit: Int = 20) async throws -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard limit > 0 else { return [] }

        return try await dbWriter.read { db in
            try Self.lookup(trimmed, limit: limit, in: db)
        }
    }

    private static func lookup(_ query: String, limit: Int, in db: Database) throws -> [SearchResult] {
        var output: [SearchResult] = []
        var folderPath: ((String) -> String?)?

        // A GRDB cursor reuses its row. Decode a complete value before advancing
        // and retain only the final results, all from the same read transaction.
        func consume(_ rows: RowCursor, rank: Double? = nil) throws {
            while let row = try rows.next() {
                let prompt = try Prompt(searchRow: row)
                var path: String?
                if let folder = prompt.folderId {
                    if folderPath == nil { folderPath = try makeFolderPathResolver(db: db) }
                    path = folderPath?(folder)
                }
                let score = try rank ?? row.decode(Double.self, forColumn: "rank")
                output.append(SearchResult(prompt: prompt, rank: score, folderPath: path))
            }
        }

        if query.isEmpty {
            let request = Prompt.order(sql: Prompt.libraryOrderingSQL)
            try consume(Row.fetchCursor(db, limit == .max ? request : request.limit(limit)), rank: 0)
            return output
        }
        // Preserve literal SQL wildcards and short Chinese substrings.
        let pattern = query.contains("%") || query.contains("_") ? nil : FTS5Pattern(matchingAllPrefixesIn: query)
        if let pattern {
            try consume(fullTextHits(pattern, limit: limit, in: db))
        }
        if output.count < limit {
            let remaining = limit == .max ? Int.max : limit - output.count
            try consume(substringHits(query, excluding: pattern, limit: remaining, in: db), rank: 1_000_000)
        }
        return output
    }

    private static func fullTextHits(_ pattern: FTS5Pattern, limit: Int, in db: Database) throws -> RowCursor {
        let sql = """
            SELECT prompts.*, bm25(prompt_fts) AS rank
            FROM prompts
            JOIN prompt_fts ON prompt_fts.rowid = prompts.rowid
            WHERE prompt_fts MATCH ?
            ORDER BY rank, isFavorite DESC, COALESCE(pinOrder, 2147483647), prompts.id
            """
        if limit == .max { return try Row.fetchCursor(db, sql: sql, arguments: [pattern]) }
        return try Row.fetchCursor(db, sql: sql + " LIMIT ?", arguments: [pattern, limit])
    }

    private static func substringHits(
        _ query: String,
        excluding pattern: FTS5Pattern?,
        limit: Int,
        in db: Database
    ) throws -> RowCursor {
        var request = Prompt.all()
        if let pattern {
            request = request.filter(
                sql: "rowid NOT IN (SELECT rowid FROM prompt_fts WHERE prompt_fts MATCH ?)",
                arguments: [pattern]
            )
        }
        // SQLite's built-in lower() only folds ASCII. Chinese-only terms
        // never need to lowercase a whole document to find a literal match.
        let fold = query.utf8.contains { (65...90).contains($0) || (97...122).contains($0) }
        func matches(_ column: String) -> String {
            fold ? "instr(lower(\(column)), lower(?)) > 0" : "instr(\(column), ?) > 0"
        }
        // Avoid expanding unrelated arrays. Always check escaped JSON with
        // json_each so escaped Unicode and punctuation remain searchable.
        let predicate = """
            \(matches("name")) OR \(matches("content"))
            OR folderId IN (SELECT id FROM folders WHERE \(matches("name")))
            OR ((\(matches("tagsJSON")) OR instr(tagsJSON, char(92)) > 0) AND EXISTS (
                SELECT 1 FROM json_each(CASE WHEN json_valid(tagsJSON) THEN tagsJSON ELSE '[]' END)
                WHERE \(matches("value"))
            ))
            """
        request = request
            .filter(sql: predicate, arguments: [query, query, query, query, query])
            .order(sql: Prompt.libraryOrderingSQL)
        return try Row.fetchCursor(db, limit == .max ? request : request.limit(limit))
    }

    private static func makeFolderPathResolver(db: Database) throws -> (String) -> String? {
        let allFolders = try Folder.fetchAll(db)
        let foldersById = Dictionary(uniqueKeysWithValues: allFolders.map { ($0.id, $0) })
        var folderPathCache: [String: String] = [:]
        var visiting = Set<String>()

        func folderPath(for folderId: String) -> String? {
            if let cached = folderPathCache[folderId] {
                return cached
            }
            guard let folder = foldersById[folderId] else { return nil }
            guard visiting.insert(folderId).inserted else {
                // Corrupted cycle fallback: show the folder name instead of recursing forever.
                return folder.name
            }
            defer { visiting.remove(folderId) }

            let path: String
            if let parentId = folder.parentId, parentId != folderId, let parentPath = folderPath(for: parentId) {
                path = "\(parentPath)/\(folder.name)"
            } else {
                path = folder.name
            }

            folderPathCache[folderId] = path
            return path
        }

        return folderPath(for:)
    }
}

// Decode by column name so older database files and the FTS rank column
// cannot shift the mapping. Throw on invalid required fields as before.
private extension Prompt {
    init(searchRow row: Row) throws {
        id = try row.decode(forColumn: Columns.id)
        name = try row.decode(forColumn: Columns.name)
        content = try row.decode(forColumn: Columns.content)
        folderId = try row.decode(forColumn: Columns.folderId)
        tagsJSON = try row.decode(forColumn: Columns.tagsJSON)
        useCount = try row.decode(forColumn: Columns.useCount)
        lastUsedAt = try row.decode(forColumn: Columns.lastUsedAt)
        isFavorite = try row.decode(forColumn: Columns.isFavorite)
        pinOrder = try row.decode(forColumn: Columns.pinOrder)
        createdAt = try row.decode(forColumn: Columns.createdAt)
        updatedAt = try row.decode(forColumn: Columns.updatedAt)
    }
}
