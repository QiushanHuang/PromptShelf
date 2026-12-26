import Foundation
import GRDB
import OSLog

// swiftlint:disable file_length

protocol RestoreFileOperations {
    func fileExists(at url: URL) -> Bool
    func copyItem(at source: URL, to destination: URL) throws
    func moveItem(at source: URL, to destination: URL) throws
    func removeItem(at url: URL) throws
}

struct DefaultRestoreFileOperations: RestoreFileOperations {
    private let fileManager = FileManager.default

    func fileExists(at url: URL) -> Bool { fileManager.fileExists(atPath: url.path) }
    func copyItem(at source: URL, to destination: URL) throws {
        try fileManager.copyItem(at: source, to: destination)
    }
    func moveItem(at source: URL, to destination: URL) throws {
        try fileManager.moveItem(at: source, to: destination)
    }
    func removeItem(at url: URL) throws { try fileManager.removeItem(at: url) }
}

/// Owns the SQLite database (GRDB) and runs migrations.
///
/// This is intentionally minimal scaffolding; MVP features (CRUD + FTS-backed search)
/// will be built on top of `dbWriter`.
enum DatabaseRestoreError: LocalizedError {
    case validationFailed(operation: String, underlying: String, cleanupFailures: [String])
    case integrityCheckFailed([String])
    case foreignKeyViolation(Int)
    case futureMigrations([String])
    case missingRequiredTables([String])
    case missingRequiredColumns(table: String, columns: [String])
    case invalidFullTextSearch
    case promotionFailed(underlying: String, rollbackFailures: [String])
    case cleanupFailed(operation: String, failures: [String])

    var errorDescription: String? {
        switch self {
        case let .validationFailed(operation, underlying, cleanupFailures):
            let task = Self.operationName(operation)
            let message = L10n.text("\(task)失败。\(underlying)", "Backup \(task) failed. \(underlying)")
            guard !cleanupFailures.isEmpty else { return message }
            let details = cleanupFailures.joined(separator: ", ")
            return message + L10n.text("\n清理临时文件也失败了。\(details)", "\nCleanup also failed. \(details)")
        case let .integrityCheckFailed(results):
            let details = results.joined(separator: ", ")
            return L10n.text("备份数据库未通过完整性检查。\(details)", "Backup integrity check failed. \(details)")
        case let .foreignKeyViolation(count):
            return L10n.text(
                "备份中有 \(count) 处外键约束错误。",
                "The backup contains \(count) foreign key \(count == 1 ? "violation" : "violations")."
            )
        case let .futureMigrations(migrations):
            let details = migrations.joined(separator: ", ")
            return L10n.text(
                "此备份由更新版本的 PromptShelf 创建（\(details)）。",
                "A newer version of PromptShelf created this backup (\(details))."
            )
        case let .missingRequiredTables(tables):
            let details = tables.joined(separator: ", ")
            return L10n.text("备份缺少必要的数据表（\(details)）。", "Required tables are missing from the backup (\(details)).")
        case let .missingRequiredColumns(table, columns):
            let details = columns.joined(separator: ", ")
            return L10n.text(
                "备份中的 \(table) 表缺少必要的列（\(details)）。",
                "Required columns are missing from the \(table) table in the backup (\(details))."
            )
        case .invalidFullTextSearch:
            return L10n.text("备份中的提示词搜索索引无效。", "The backup has an invalid prompt search index.")
        case let .promotionFailed(underlying, rollbackFailures):
            let message = L10n.text("无法应用备份。\(underlying)", "Couldn’t install the backup. \(underlying)")
            guard !rollbackFailures.isEmpty else { return message }
            let details = rollbackFailures.joined(separator: ", ")
            return message + L10n.text("\n回滚也失败了。\(details)", "\nRollback also failed. \(details)")
        case let .cleanupFailed(operation, failures):
            let task = Self.operationName(operation)
            let details = failures.joined(separator: ", ")
            return L10n.text("\(task)的清理工作失败。\(details)", "Cleanup for \(task) failed. \(details)")
        }
    }

    // Keep operation identifiers stable for diagnostics and translate only the presentation.
    private static func operationName(_ operation: String) -> String {
        switch operation {
        case "copy": L10n.text("复制备份", "copy")
        case "validation": L10n.text("验证备份", "validation")
        case "staging": L10n.text("准备恢复文件", "staging")
        case "pending journal": L10n.text("待恢复数据库日志", "the pending restore journal")
        default: operation
        }
    }
}

// Restore orchestration intentionally stays with migration/schema ownership.
// swiftlint:disable type_body_length
final class DatabaseManager {
    private static let restoreLogger = Logger(subsystem: "Promptly", category: "DatabaseRestore")

    static let shared = DatabaseManager()

    private let logger = Logger(subsystem: "Promptly", category: "Database")

    private let queue: DatabaseQueue

    /// Use `read {}` / `write {}` on this writer.
    let dbWriter: any DatabaseWriter

    private init() {
        do {
            let url = try Self.databaseURL()
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            try Self.applyPendingRestoreIfNeeded(databaseURL: url)

            var config = Configuration()
            config.prepareDatabase { [logger] db in
                #if DEBUG
                if UserDefaults.standard.bool(forKey: "debugSQLTrace") {
                    db.trace { logger.debug("SQL: \($0, privacy: .private)") }
                }
                #endif
            }

            queue = try DatabaseQueue(path: url.path, configuration: config)
            try Self.migrator.migrate(queue)
            dbWriter = queue
        } catch {
            fatalError("Failed to set up database: \(error)")
        }
    }

    func backup(to destinationURL: URL) async throws {
        let database = try Self.databaseURL()
        let reserved = [database, Self.restoreURL(forDatabaseURL: database), Self.previousURL(forDatabaseURL: database)]
            .flatMap { Self.databaseFamily(for: $0) }
        try await DatabaseBackup.export(from: dbWriter, to: destinationURL, protecting: reserved)
    }

    func stageRestore(from sourceURL: URL) throws {
        let databaseURL = try Self.databaseURL()
        try Self.stageRestore(from: sourceURL, databaseURL: databaseURL)
    }

    private static func databaseURL() throws -> URL {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "PromptIslandUnitHost-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true
                )
                .appendingPathComponent("promptly.sqlite")
        }
        #endif

        #if UI_TEST_HOST
        if let testURL = UITestLaunchConfiguration.active?.databaseURL {
            return testURL
        }
        #endif
        if let overridePath = ProcessInfo.processInfo.environment["PROMPTLY_DATABASE_PATH"],
           !overridePath.isEmpty {
            return URL(fileURLWithPath: overridePath, isDirectory: false)
        }

        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        return appSupport
            .appendingPathComponent("PromptShelf", isDirectory: true)
            .appendingPathComponent("promptly.sqlite", isDirectory: false)
    }

    #if DEBUG
    func seedStandardUITestFixture() throws {
        try queue.write { db in
            try StandardUITestFixture.seed(in: db)
            try StandardUITestFixture.verify(in: db)
        }
    }
    #endif

    private static func restoreURL(forDatabaseURL databaseURL: URL) -> URL {
        siblingURL(for: databaseURL, role: "restore")
    }

    private static func previousURL(forDatabaseURL databaseURL: URL) -> URL {
        siblingURL(for: databaseURL, role: "previous")
    }

    // swiftlint:disable:next function_body_length
    private static func stageRestore(
        from sourceURL: URL,
        databaseURL: URL,
        fileOperations: any RestoreFileOperations = DefaultRestoreFileOperations()
    ) throws {
        let validationURL = siblingURL(
            for: databaseURL,
            role: "restore-validation-\(UUID().uuidString)"
        )
        let pendingURL = restoreURL(forDatabaseURL: databaseURL)

        do {
            try fileOperations.copyItem(at: sourceURL, to: validationURL)
        } catch {
            let cleanup = cleanupArtifacts(databaseFamily(for: validationURL), using: fileOperations)
            throw DatabaseRestoreError.validationFailed(
                operation: "copy",
                underlying: error.localizedDescription,
                cleanupFailures: cleanup
            )
        }
        do {
            do {
                try validateRestoreCopy(at: validationURL)
            } catch let error as DatabaseRestoreError {
                throw error
            } catch {
                throw DatabaseRestoreError.validationFailed(
                    operation: "validation",
                    underlying: error.localizedDescription,
                    cleanupFailures: []
                )
            }
            try removeSidecars(for: validationURL, using: fileOperations)
            let displacedURL = siblingURL(
                for: databaseURL,
                role: "restore-superseded-\(UUID().uuidString)"
            )
            var moves = zip(databaseFamily(for: pendingURL), databaseFamily(for: displacedURL))
                .filter { fileOperations.fileExists(at: $0.0) }
                .map { ($0.0, $0.1) }
            moves.append((validationURL, pendingURL))
            try performMovesWithRollback(moves, using: fileOperations)
            let cleanupFailures = cleanupArtifacts(databaseFamily(for: displacedURL), using: fileOperations)
            if !cleanupFailures.isEmpty {
                throw DatabaseRestoreError.cleanupFailed(
                    operation: "pending journal",
                    failures: cleanupFailures
                )
            }
        } catch {
            let cleanup = cleanupArtifacts(databaseFamily(for: validationURL), using: fileOperations)
            if let restoreError = error as? DatabaseRestoreError, cleanup.isEmpty { throw restoreError }
            throw DatabaseRestoreError.validationFailed(
                operation: "staging",
                underlying: error.localizedDescription,
                cleanupFailures: cleanup
            )
        }
    }

    private static func applyPendingRestoreIfNeeded(
        databaseURL: URL,
        fileOperations: any RestoreFileOperations = DefaultRestoreFileOperations()
    ) throws {
        let restoreURL = restoreURL(forDatabaseURL: databaseURL)
        guard fileOperations.fileExists(at: restoreURL) else { return }

        let preferredPreviousURL = previousURL(forDatabaseURL: databaseURL)
        let previousURL: URL
        if databaseFamily(for: preferredPreviousURL).contains(where: fileOperations.fileExists) {
            previousURL = siblingURL(
                for: databaseURL,
                role: "previous-\(UUID().uuidString)"
            )
        } else {
            previousURL = preferredPreviousURL
        }
        let liveFiles = databaseFamily(for: databaseURL)
        let previousFiles = databaseFamily(for: previousURL)
        let quarantineURL = siblingURL(
            for: databaseURL,
            role: "restore-sidecars-\(UUID().uuidString)"
        )
        var moves = zip(liveFiles, previousFiles)
            .filter { fileOperations.fileExists(at: $0.0) }
            .map { ($0.0, $0.1) }
        moves += zip(databaseFamily(for: restoreURL).dropFirst(), databaseFamily(for: quarantineURL).dropFirst())
            .filter { fileOperations.fileExists(at: $0.0) }
            .map { ($0.0, $0.1) }
        moves.append((restoreURL, databaseURL))
        try performMovesWithRollback(moves, using: fileOperations)
        let cleanupFailures = cleanupArtifacts(databaseFamily(for: quarantineURL), using: fileOperations)
        if !cleanupFailures.isEmpty {
            let diagnostic = cleanupFailures.joined(separator: "; ")
            restoreLogger.error(
                "Post-commit sidecar journal cleanup failed: \(diagnostic, privacy: .private)"
            )
        }
    }

    #if DEBUG
    private static func validateRestoreSource(at sourceURL: URL) throws {
        let validationURL = siblingURL(
            for: sourceURL,
            role: "validation-\(UUID().uuidString)"
        )
        let operations = DefaultRestoreFileOperations()
        do {
            try operations.copyItem(at: sourceURL, to: validationURL)
        } catch {
            let cleanup = cleanupArtifacts(databaseFamily(for: validationURL), using: operations)
            throw DatabaseRestoreError.validationFailed(
                operation: "copy",
                underlying: error.localizedDescription,
                cleanupFailures: cleanup
            )
        }
        do {
            try validateRestoreCopy(at: validationURL)
        } catch {
            let cleanup = cleanupArtifacts(databaseFamily(for: validationURL), using: operations)
            if let restoreError = error as? DatabaseRestoreError, cleanup.isEmpty { throw restoreError }
            throw DatabaseRestoreError.validationFailed(
                operation: "validation",
                underlying: error.localizedDescription,
                cleanupFailures: cleanup
            )
        }
        let cleanup = cleanupArtifacts(databaseFamily(for: validationURL), using: operations)
        if !cleanup.isEmpty {
            throw DatabaseRestoreError.cleanupFailed(operation: "validation", failures: cleanup)
        }
    }
    #endif

    private static func siblingURL(for databaseURL: URL, role: String) -> URL {
        let fileExtension = databaseURL.pathExtension
        let stem = databaseURL.deletingPathExtension().lastPathComponent
        let filename = fileExtension.isEmpty ? "\(stem).\(role)" : "\(stem).\(role).\(fileExtension)"
        return databaseURL.deletingLastPathComponent().appendingPathComponent(filename)
    }

    // swiftlint:disable:next function_body_length
    private static func validateRestoreCopy(at url: URL) throws {
        let queue = try DatabaseQueue(path: url.path)
        try requireIntegrity(in: queue)

        let applied = try queue.read { db in try migrator.appliedIdentifiers(db) }
        let future = applied.subtracting(migrator.migrations).sorted()
        if !future.isEmpty { throw DatabaseRestoreError.futureMigrations(future) }

        try migrator.migrate(queue)
        try requireIntegrity(in: queue)

        let foreignKeyFailures = try queue.read { db in
            try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").count
        }
        if foreignKeyFailures > 0 {
            throw DatabaseRestoreError.foreignKeyViolation(foreignKeyFailures)
        }

        try queue.read { db in
            let availableTables = try Set(
                String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
            )
            let requiredTables = Set([Folder.databaseTableName, Prompt.databaseTableName])
            let missing = requiredTables.subtracting(availableTables).sorted()
            if !missing.isEmpty { throw DatabaseRestoreError.missingRequiredTables(missing) }

            let requiredColumns: [String: Set<String>] = [
                Folder.databaseTableName: ["id", "name", "parentId", "sortOrder", "color", "createdAt", "updatedAt"],
                Prompt.databaseTableName: [
                    "id", "name", "content", "folderId", "tagsJSON", "useCount", "lastUsedAt",
                    "isFavorite", "pinOrder", "createdAt", "updatedAt"
                ]
            ]
            for (table, required) in requiredColumns {
                let available = Set(try db.columns(in: table).map(\.name))
                let missingColumns = required.subtracting(available).sorted()
                if !missingColumns.isEmpty {
                    throw DatabaseRestoreError.missingRequiredColumns(table: table, columns: missingColumns)
                }
            }

            let folders = try Folder.fetchAll(db).reduce(into: [String: Folder]()) { $0[$1.id] = $1 }
            try FolderHierarchy.validate(folders: folders)

            let ftsDefinition = try String.fetchOne(
                db,
                sql: "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'prompt_fts'"
            )
            let ftsSQL = ftsDefinition?.lowercased()
            guard let ftsSQL,
                  ftsSQL.contains("virtual table"),
                  ftsSQL.contains("fts5"),
                  ftsSQL.contains("content='prompts'") else {
                throw DatabaseRestoreError.invalidFullTextSearch
            }
            let ftsColumns = Set(try db.columns(in: "prompt_fts").map(\.name))
            guard ftsColumns.isSuperset(of: ["name", "content", "tagsJSON"]) else {
                throw DatabaseRestoreError.invalidFullTextSearch
            }
            let synchronizationTriggers = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) FROM sqlite_master
                    WHERE type = 'trigger' AND tbl_name = ? AND sql LIKE '%prompt_fts%'
                    """,
                arguments: [Prompt.databaseTableName]
            ) ?? 0
            guard synchronizationTriggers >= 3 else { throw DatabaseRestoreError.invalidFullTextSearch }

        }
        do {
            try queue.write { db in
                let token = "promptlyrestoreprobe\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
                try db.execute(
                    sql: "INSERT INTO prompts (id, name, content) VALUES (?, ?, ?)",
                    arguments: [UUID().uuidString, token, token]
                )
                let matches = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM prompt_fts WHERE prompt_fts MATCH ?",
                    arguments: [token]
                ) ?? 0
                guard matches == 1 else { throw DatabaseRestoreError.invalidFullTextSearch }
                throw DatabaseRestoreProbeRollback()
            }
        } catch is DatabaseRestoreProbeRollback {
            // Expected: throwing rolls back the operational probe transaction.
        }
    }

    private struct DatabaseRestoreProbeRollback: Error {}

    private static func requireIntegrity(in queue: DatabaseQueue) throws {
        let results = try queue.read { db in
            try String.fetchAll(db, sql: "PRAGMA integrity_check")
        }
        if results != ["ok"] {
            throw DatabaseRestoreError.integrityCheckFailed(results)
        }
    }

    private static func databaseFamily(for url: URL) -> [URL] {
        [url, URL(fileURLWithPath: url.path + "-wal"), URL(fileURLWithPath: url.path + "-shm")]
    }

    private static func removeSidecars(
        for url: URL,
        using operations: any RestoreFileOperations
    ) throws {
        for sidecar in databaseFamily(for: url).dropFirst() where operations.fileExists(at: sidecar) {
            try operations.removeItem(at: sidecar)
        }
    }

    private static func cleanupArtifacts(
        _ urls: [URL],
        using operations: any RestoreFileOperations
    ) -> [String] {
        var failures: [String] = []
        for url in urls where operations.fileExists(at: url) {
            do { try operations.removeItem(at: url) } catch { failures.append(error.localizedDescription) }
        }
        return failures
    }

    private static func performMovesWithRollback(
        _ moves: [(URL, URL)],
        using operations: any RestoreFileOperations
    ) throws {
        var completed: [(URL, URL)] = []
        do {
            for move in moves {
                try operations.moveItem(at: move.0, to: move.1)
                completed.append(move)
            }
        } catch {
            let primary = error.localizedDescription
            var rollbackFailures: [String] = []
            for move in completed.reversed() {
                do {
                    try operations.moveItem(at: move.1, to: move.0)
                } catch {
                    rollbackFailures.append(error.localizedDescription)
                }
            }
            throw DatabaseRestoreError.promotionFailed(
                underlying: primary,
                rollbackFailures: rollbackFailures
            )
        }
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.create(table: Folder.databaseTableName) { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("parentId", .text)
                    .references(Folder.databaseTableName, column: "id", onDelete: .cascade)
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
                t.column("color", .text)
                t.column("createdAt", .datetime).notNull().defaults(sql: "CURRENT_TIMESTAMP")
                t.column("updatedAt", .datetime).notNull().defaults(sql: "CURRENT_TIMESTAMP")
            }

            try db.create(table: Prompt.databaseTableName) { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("content", .text).notNull()
                t.column("folderId", .text)
                    .references(Folder.databaseTableName, column: "id", onDelete: .setNull)
                t.column("tagsJSON", .text).notNull().defaults(to: "[]")
                t.column("useCount", .integer).notNull().defaults(to: 0)
                t.column("lastUsedAt", .datetime)
                t.column("isFavorite", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull().defaults(sql: "CURRENT_TIMESTAMP")
                t.column("updatedAt", .datetime).notNull().defaults(sql: "CURRENT_TIMESTAMP")
            }

            // External-content FTS5 table (GRDB keeps it synchronized).
            try db.create(virtualTable: "prompt_fts", using: FTS5()) { t in
                t.synchronize(withTable: Prompt.databaseTableName)
                t.tokenizer = .porter()
                t.column("name")
                t.column("content")
                t.column("tagsJSON")
            }
        }

        migrator.registerMigration("v2-pin-order") { db in
            // Malformed restore candidates are diagnosed by validateRestoreCopy after migration.
            guard try db.tableExists(Prompt.databaseTableName) else { return }
            try db.alter(table: Prompt.databaseTableName) { table in
                table.add(column: "pinOrder", .integer)
            }
            let columns = Set(try db.columns(in: Prompt.databaseTableName).map(\.name))
            if columns.isSuperset(of: ["id", "name", "isFavorite"]) {
                try PromptPinOrdering.assignMissingRanks(in: db)
            }
        }

        migrator.registerMigration("v3-workspace-references") { db in
            try db.create(table: "workspace_references") { table in
                table.column("id", .text).primaryKey()
                table.column("payload", .text).notNull()
            }
        }

        migrator.registerMigration("v4-workspace-drafts") { db in
            try db.create(table: "workspace_drafts") { table in
                table.column("id", .text).primaryKey()
                table.column("payload", .blob).notNull()
            }
        }

        migrator.registerMigration("v5-conditional-prompt-index") { db in
            try PromptSearchIndex.installConditionalUpdates(db)
        }

        return migrator
    }
}

#if DEBUG
enum StandardUITestFixture {
    static let rootFolderID = "ui-root-folder"
    static let childFolderID = "ui-child-folder"
    static let promptID = "ui-seed-prompt"
    static let promptName = "UI Seed Prompt"
    static let promptContent = "Seed prompt content for UI smoke tests."

    static func seed(in db: Database) throws {
        var root = Folder(id: rootFolderID, name: "UI Root Folder", sortOrder: 0)
        try root.save(db)
        var child = Folder(id: childFolderID, name: "UI Child Folder", parentId: rootFolderID, sortOrder: 0)
        try child.save(db)
        var prompt = Prompt(
            id: promptID,
            name: promptName,
            content: promptContent,
            folderId: childFolderID
        )
        try prompt.save(db)
    }

    static func verify(in db: Database) throws {
        guard let root = try Folder.fetchOne(db, key: rootFolderID),
              root.name == "UI Root Folder",
              root.parentId == nil else {
            throw StandardUITestFixtureError.invalidRootFolder
        }
        guard let child = try Folder.fetchOne(db, key: childFolderID),
              child.name == "UI Child Folder",
              child.parentId == rootFolderID else {
            throw StandardUITestFixtureError.invalidChildFolder
        }
        guard let prompt = try Prompt.fetchOne(db, key: promptID),
              prompt.name == promptName,
              prompt.content == promptContent,
              prompt.folderId == childFolderID else {
            throw StandardUITestFixtureError.invalidPrompt
        }
    }
}

enum StandardUITestFixtureError: LocalizedError {
    case invalidRootFolder
    case invalidChildFolder
    case invalidPrompt

    var errorDescription: String? {
        switch self {
        case .invalidRootFolder:
            return "UI-test root-folder fixture did not match its expected value."
        case .invalidChildFolder:
            return "UI-test child-folder fixture did not match its expected value."
        case .invalidPrompt:
            return "UI-test prompt fixture did not match its expected value."
        }
    }
}
#endif
// swiftlint:enable type_body_length

#if DEBUG
extension DatabaseManager {
    static func test_validateRestoreSource(at sourceURL: URL) throws {
        try validateRestoreSource(at: sourceURL)
    }

    static func test_applyPendingRestoreIfNeeded(databaseURL: URL) throws {
        try applyPendingRestoreIfNeeded(databaseURL: databaseURL)
    }

    static func test_applyPendingRestoreIfNeeded(
        databaseURL: URL,
        fileOperations: any RestoreFileOperations
    ) throws {
        try applyPendingRestoreIfNeeded(databaseURL: databaseURL, fileOperations: fileOperations)
    }

    static func test_stageRestore(from sourceURL: URL, databaseURL: URL) throws {
        try stageRestore(from: sourceURL, databaseURL: databaseURL)
    }

    static func test_stageRestore(
        from sourceURL: URL,
        databaseURL: URL,
        fileOperations: any RestoreFileOperations
    ) throws {
        try stageRestore(from: sourceURL, databaseURL: databaseURL, fileOperations: fileOperations)
    }

    static func test_restoreURL(for databaseURL: URL) -> URL {
        restoreURL(forDatabaseURL: databaseURL)
    }

    static func test_previousURL(for databaseURL: URL) -> URL {
        previousURL(forDatabaseURL: databaseURL)
    }
}
#endif
