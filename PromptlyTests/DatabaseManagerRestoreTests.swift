import Foundation
import XCTest
import GRDB
@testable import Promptly

// swiftlint:disable file_length

// Restore coverage intentionally keeps the complete failure matrix together.
// swiftlint:disable type_body_length
final class DatabaseManagerRestoreTests: XCTestCase {
    private var tempDirectoryURL: URL?

    override func setUpWithError() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DatabaseManagerRestoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempDirectoryURL = url
    }

    override func tearDownWithError() throws {
        if let tempDirectoryURL {
            try? FileManager.default.removeItem(at: tempDirectoryURL)
        }
        tempDirectoryURL = nil
    }

    func test_validateRestoreSource_withMissingRequiredTables_throws() throws {
        let sourceURL = try makeURL(name: "missing.sqlite")
        try createSourceDatabase(at: sourceURL, includeFolders: true, includePrompts: false)

        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL))
    }

    func test_validateRestoreSource_withRequiredTables_doesNotThrow() throws {
        let sourceURL = try makeURL(name: "valid.sqlite")
        try createProductionDatabase(at: sourceURL)

        XCTAssertNoThrow(try DatabaseManager.test_validateRestoreSource(at: sourceURL))
    }

    func test_validateRestoreSource_withFolderCycle_throws() throws {
        let sourceURL = try makeURL(name: "cycle.sqlite")
        try createProductionDatabase(at: sourceURL)
        let queue = try DatabaseQueue(path: sourceURL.path)
        try queue.write { db in
            var folder = Folder(id: "cycle", name: "Cycle", parentId: "cycle")
            try folder.insert(db)
        }
        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL))
    }

    func test_stageRestore_validDatabase_doesNotMutateSource() throws {
        let sourceURL = try makeURL(name: "source.sqlite")
        let liveURL = try makeURL(name: "promptly.sqlite")
        try createProductionDatabase(at: sourceURL)
        let original = try Data(contentsOf: sourceURL)

        try DatabaseManager.test_stageRestore(from: sourceURL, databaseURL: liveURL)

        XCTAssertEqual(try Data(contentsOf: sourceURL), original)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: DatabaseManager.test_restoreURL(for: liveURL).path
        ))
    }

    func test_validateRestoreSource_withUnknownMigration_throwsFutureMigrationError() throws {
        let sourceURL = try makeURL(name: "future.sqlite")
        try createProductionDatabase(at: sourceURL)
        let queue = try DatabaseQueue(path: sourceURL.path)
        try queue.write { db in
            try db.execute(sql: "INSERT INTO grdb_migrations(identifier) VALUES ('v999')")
        }
        try queue.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }

        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL)) { error in
            guard case DatabaseRestoreError.futureMigrations = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func test_validateRestoreSource_withMissingRequiredColumn_throws() throws {
        let sourceURL = try makeURL(name: "missing-column.sqlite")
        try createSourceDatabase(at: sourceURL, includeFolders: true, includePrompts: true)

        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL)) { error in
            guard case DatabaseRestoreError.missingRequiredColumns = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func test_validateRestoreSource_withForeignKeyViolation_throws() throws {
        let sourceURL = try makeURL(name: "foreign-key.sqlite")
        try createProductionDatabase(at: sourceURL)
        let queue = try DatabaseQueue(path: sourceURL.path)
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            try db.execute(
                sql: "INSERT INTO prompts (id, name, content, folderId) VALUES ('p', 'P', 'C', 'missing')"
            )
        }

        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL)) { error in
            guard case DatabaseRestoreError.foreignKeyViolation = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func test_validateRestoreSource_withMissingFTS_throws() throws {
        let sourceURL = try makeURL(name: "missing-fts.sqlite")
        try createProductionDatabase(at: sourceURL)
        let queue = try DatabaseQueue(path: sourceURL.path)
        try queue.write { db in try db.drop(table: "prompt_fts") }
        try queue.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }

        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL)) { error in
            guard case DatabaseRestoreError.invalidFullTextSearch = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func test_stageRestore_withInvalidBackup_leavesLiveAndPendingUntouched() throws {
        let sourceURL = try makeURL(name: "invalid.sqlite")
        let databaseURL = try makeURL(name: "promptly.sqlite")
        try Data("not sqlite".utf8).write(to: sourceURL)
        try createMarkerDatabase(at: databaseURL, marker: "original")

        XCTAssertThrowsError(try DatabaseManager.test_stageRestore(
            from: sourceURL,
            databaseURL: databaseURL
        )) { error in
            XCTAssertTrue(error is DatabaseRestoreError, "Unexpected untyped error: \(error)")
        }

        XCTAssertEqual(try marker(at: databaseURL), "original")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: DatabaseManager.test_restoreURL(for: databaseURL).path
        ))
    }

    func test_stageRestore_preV1Database_isMigratedBeforeStaging() throws {
        let sourceURL = try makeURL(name: "pre-v1.sqlite")
        let liveURL = try makeURL(name: "promptly.sqlite")
        _ = try DatabaseQueue(path: sourceURL.path)

        try DatabaseManager.test_stageRestore(from: sourceURL, databaseURL: liveURL)

        let pending = try DatabaseQueue(path: DatabaseManager.test_restoreURL(for: liveURL).path)
        XCTAssertTrue(try pending.read { try $0.tableExists("prompts") })
        XCTAssertTrue(try pending.read { try $0.tableExists("prompt_fts") })
    }

    func test_stageRestore_whenCopyPartiallyFails_cleansTempAndThrowsTypedError() throws {
        let sourceURL = try makeURL(name: "source.sqlite")
        let liveURL = try makeURL(name: "promptly.sqlite")
        try createProductionDatabase(at: sourceURL)

        XCTAssertThrowsError(try DatabaseManager.test_stageRestore(
            from: sourceURL,
            databaseURL: liveURL,
            fileOperations: FailingRestoreFileOperations(failCopy: true)
        )) { error in
            guard case DatabaseRestoreError.validationFailed(operation: "copy", _, []) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
        let leftovers = try FileManager.default
            .contentsOfDirectory(
            at: liveURL.deletingLastPathComponent(),
            includingPropertiesForKeys: nil
            )
            .filter { $0.lastPathComponent.contains("restore-validation") }
        XCTAssertTrue(leftovers.isEmpty)
    }

    func test_stageRestore_whenCopyAndCleanupFail_preservesBothDiagnostics() throws {
        let sourceURL = try makeURL(name: "source.sqlite")
        let liveURL = try makeURL(name: "promptly.sqlite")
        try createProductionDatabase(at: sourceURL)

        XCTAssertThrowsError(try DatabaseManager.test_stageRestore(
            from: sourceURL,
            databaseURL: liveURL,
            fileOperations: FailingRestoreFileOperations(failCopy: true, failRemove: true)
        )) { error in
            guard case let DatabaseRestoreError.validationFailed(operation, primary, cleanup) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(operation, "copy")
            XCTAssertFalse(primary.isEmpty)
            XCTAssertEqual(cleanup.count, 1)
        }
    }

    func test_stageRestore_withExistingPendingFamily_displacesItReversibly() throws {
        let sourceURL = try makeURL(name: "source.sqlite")
        let liveURL = try makeURL(name: "promptly.sqlite")
        let pendingURL = DatabaseManager.test_restoreURL(for: liveURL)
        try createProductionDatabase(at: sourceURL)
        try createMarkerDatabase(at: pendingURL, marker: "older pending")
        try Data("wal".utf8).write(to: URL(fileURLWithPath: pendingURL.path + "-wal"))
        try Data("shm".utf8).write(to: URL(fileURLWithPath: pendingURL.path + "-shm"))

        try DatabaseManager.test_stageRestore(from: sourceURL, databaseURL: liveURL)

        let pending = try DatabaseQueue(path: pendingURL.path)
        XCTAssertTrue(try pending.read { try $0.tableExists("prompts") })
        let displaced = try FileManager.default
            .contentsOfDirectory(
                at: liveURL.deletingLastPathComponent(),
                includingPropertiesForKeys: nil
            )
            .filter { $0.lastPathComponent.hasPrefix("promptly.restore-superseded-") }
        XCTAssertTrue(displaced.isEmpty)
    }

    func test_stageRestore_existingPendingFailureAtEveryMove_restoresOldPending() throws {
        for failingMove in 1...4 {
            let directory = try makeURL(name: "stage-failure-\(failingMove)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let sourceURL = directory.appendingPathComponent("source.sqlite")
            let liveURL = directory.appendingPathComponent("promptly.sqlite")
            let pendingURL = DatabaseManager.test_restoreURL(for: liveURL)
            try createProductionDatabase(at: sourceURL)
            try createMarkerDatabase(at: pendingURL, marker: "old pending")
            try Data().write(to: URL(fileURLWithPath: pendingURL.path + "-wal"))
            try Data().write(to: URL(fileURLWithPath: pendingURL.path + "-shm"))

            XCTAssertThrowsError(try DatabaseManager.test_stageRestore(
                from: sourceURL,
                databaseURL: liveURL,
                fileOperations: FailingRestoreFileOperations(failMoveNumber: failingMove)
            ))
            XCTAssertEqual(try marker(at: pendingURL), "old pending")
            XCTAssertTrue(FileManager.default.fileExists(atPath: pendingURL.path + "-wal"))
            XCTAssertTrue(FileManager.default.fileExists(atPath: pendingURL.path + "-shm"))
        }
    }

    func test_validateRestoreSource_withCorruptBTree_throwsIntegrityCheckFailed() throws {
        let sourceURL = try makeURL(name: "integrity.sqlite")
        do {
            let queue = try DatabaseQueue(path: sourceURL.path)
            try queue.writeWithoutTransaction { db in
                try db.execute(sql: "PRAGMA page_size = 1024")
                try db.execute(sql: "VACUUM")
                try db.execute(sql: "CREATE TABLE payload (id INTEGER PRIMARY KEY, value TEXT)")
                for index in 0..<500 {
                    try db.execute(
                        sql: "INSERT INTO payload(value) VALUES (?)",
                        arguments: [String(repeating: "x", count: 100) + String(index)]
                    )
                }
                try db.execute(sql: "DROP TABLE payload")
                try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
            }
        }
        var bytes = try Data(contentsOf: sourceURL)
        let header = [UInt8](bytes.prefix(100))
        let trunkPage = header[32...35].reduce(0) { ($0 << 8) | Int($1) }
        XCTAssertGreaterThan(trunkPage, 0)
        let trunkOffset = (trunkPage - 1) * 1_024
        bytes.replaceSubrange(trunkOffset..<(trunkOffset + 4), with: [0xFF, 0xFF, 0xFF, 0xFF])
        try bytes.write(to: sourceURL)

        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL)) { error in
            guard case DatabaseRestoreError.integrityCheckFailed = error else {
                return XCTFail("Expected integrity failure, got \(error)")
            }
        }
    }

    func test_applyPendingRestoreIfNeeded_whenRollbackMoveFails_reportsPrimaryAndRollback() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
        try createMarkerDatabase(at: databaseURL, marker: "original")
        try createMarkerDatabase(at: restoreURL, marker: "restored")
        try Data().write(to: URL(fileURLWithPath: databaseURL.path + "-wal"))
        try Data().write(to: URL(fileURLWithPath: databaseURL.path + "-shm"))

        XCTAssertThrowsError(try DatabaseManager.test_applyPendingRestoreIfNeeded(
            databaseURL: databaseURL,
            fileOperations: FailingRestoreFileOperations(failMoveNumbers: [4, 5])
        )) { error in
            guard case let DatabaseRestoreError.promotionFailed(primary, rollback) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertFalse(primary.isEmpty)
            XCTAssertEqual(rollback.count, 1)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: restoreURL.path))
    }

    func test_validateRestoreSource_withMissingFTSTrigger_throws() throws {
        let sourceURL = try makeURL(name: "missing-fts-trigger.sqlite")
        try createProductionDatabase(at: sourceURL)
        let queue = try DatabaseQueue(path: sourceURL.path)
        try queue.write { db in
            let trigger = try String.fetchOne(
                db,
                sql: "SELECT name FROM sqlite_master WHERE type = 'trigger' AND sql LIKE '%prompt_fts%' LIMIT 1"
            )
            try db.execute(sql: "DROP TRIGGER \"\(try XCTUnwrap(trigger))\"")
        }
        try queue.writeWithoutTransaction { db in try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }

        XCTAssertThrowsError(try DatabaseManager.test_validateRestoreSource(at: sourceURL)) { error in
            guard case DatabaseRestoreError.invalidFullTextSearch = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func test_applyPendingRestoreIfNeeded_withStalePrevious_preservesItAndRetainsNewPrevious() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
        let previousURL = DatabaseManager.test_previousURL(for: databaseURL)
        try createMarkerDatabase(at: databaseURL, marker: "original")
        try createMarkerDatabase(at: restoreURL, marker: "restored")
        try createMarkerDatabase(at: previousURL, marker: "older")

        try DatabaseManager.test_applyPendingRestoreIfNeeded(databaseURL: databaseURL)

        XCTAssertEqual(try marker(at: previousURL), "older")
        let retained = try FileManager.default
            .contentsOfDirectory(
                at: databaseURL.deletingLastPathComponent(),
                includingPropertiesForKeys: nil
            )
            .filter { $0.lastPathComponent.hasPrefix("promptly.previous-") }
        XCTAssertEqual(retained.count, 1)
        XCTAssertEqual(try marker(at: try XCTUnwrap(retained.first)), "original")
    }

    func test_applyPendingRestoreIfNeeded_replacesDatabaseAndCreatesPreviousSnapshot() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)

        try createMarkerDatabase(at: databaseURL, marker: "original")
        try createMarkerDatabase(at: restoreURL, marker: "restored")

        try DatabaseManager.test_applyPendingRestoreIfNeeded(databaseURL: databaseURL)

        let previousURL = databaseURL
            .deletingLastPathComponent()
            .appendingPathComponent("promptly.previous.sqlite", isDirectory: false)

        XCTAssertFalse(FileManager.default.fileExists(atPath: restoreURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: previousURL.path))

        let queue = try DatabaseQueue(path: databaseURL.path)
        let marker = try queue.read { db in
            try String.fetchOne(db, sql: "SELECT name FROM marker LIMIT 1")
        }
        XCTAssertEqual(marker, "restored")
    }

    func test_applyPendingRestoreIfNeeded_preservesLiveSidecarsWithPreviousDatabase() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
        try createMarkerDatabase(at: databaseURL, marker: "original")
        try createMarkerDatabase(at: restoreURL, marker: "restored")
        try Data("wal".utf8).write(to: URL(fileURLWithPath: databaseURL.path + "-wal"))
        try Data("shm".utf8).write(to: URL(fileURLWithPath: databaseURL.path + "-shm"))

        try DatabaseManager.test_applyPendingRestoreIfNeeded(databaseURL: databaseURL)

        let previous = DatabaseManager.test_previousURL(for: databaseURL)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: previous.path + "-wal")), Data("wal".utf8))
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: previous.path + "-shm")), Data("shm".utf8))
    }

    func test_applyPendingRestoreIfNeeded_retainedPreviousReplaysCommittedWALRow() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let walSourceURL = try makeURL(name: "wal-source.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
        let sourceQueue = try DatabaseQueue(path: walSourceURL.path)
        try sourceQueue.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA wal_autocheckpoint = 0")
        }
        try sourceQueue.write { db in
            try db.execute(sql: "CREATE TABLE committed (value TEXT NOT NULL)")
            try db.execute(sql: "INSERT INTO committed(value) VALUES ('from wal')")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: walSourceURL.path + "-wal"))
        for suffix in ["", "-wal", "-shm"] {
            try FileManager.default.copyItem(
                at: URL(fileURLWithPath: walSourceURL.path + suffix),
                to: URL(fileURLWithPath: databaseURL.path + suffix)
            )
        }
        try createMarkerDatabase(at: restoreURL, marker: "restored")

        try DatabaseManager.test_applyPendingRestoreIfNeeded(databaseURL: databaseURL)

        let previous = try DatabaseQueue(path: DatabaseManager.test_previousURL(for: databaseURL).path)
        let value = try previous.read { db in try String.fetchOne(db, sql: "SELECT value FROM committed") }
        XCTAssertEqual(value, "from wal")
    }

    func test_applyPendingRestoreIfNeeded_cleansPendingSidecarJournalAfterSuccess() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
        try createMarkerDatabase(at: databaseURL, marker: "original")
        try createMarkerDatabase(at: restoreURL, marker: "restored")
        try Data().write(to: URL(fileURLWithPath: restoreURL.path + "-wal"))
        try Data().write(to: URL(fileURLWithPath: restoreURL.path + "-shm"))

        try DatabaseManager.test_applyPendingRestoreIfNeeded(databaseURL: databaseURL)

        let artifacts = try FileManager.default
            .contentsOfDirectory(atPath: databaseURL.deletingLastPathComponent().path)
            .filter { $0.hasPrefix("promptly.restore-sidecars-") }
        XCTAssertTrue(artifacts.isEmpty)
    }

    func test_applyPendingRestoreIfNeeded_postCommitCleanupFailureDoesNotFailStartup() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
        try createMarkerDatabase(at: databaseURL, marker: "original")
        try createMarkerDatabase(at: restoreURL, marker: "restored")
        try Data().write(to: URL(fileURLWithPath: restoreURL.path + "-wal"))

        XCTAssertNoThrow(try DatabaseManager.test_applyPendingRestoreIfNeeded(
            databaseURL: databaseURL,
            fileOperations: FailingRestoreFileOperations(failRemove: true)
        ))
        XCTAssertEqual(try marker(at: databaseURL), "restored")
        XCTAssertEqual(try marker(at: DatabaseManager.test_previousURL(for: databaseURL)), "original")
    }

    func test_restorePaths_forDifferentDatabaseNames_doNotCollideOrCrossInstall() throws {
        let directory = try XCTUnwrap(tempDirectoryURL)
        let first = directory.appendingPathComponent("first.sqlite")
        let second = directory.appendingPathComponent("second.sqlite")
        let firstPending = DatabaseManager.test_restoreURL(for: first)
        let secondPending = DatabaseManager.test_restoreURL(for: second)
        XCTAssertNotEqual(firstPending, secondPending)
        XCTAssertNotEqual(DatabaseManager.test_previousURL(for: first), DatabaseManager.test_previousURL(for: second))
        try createMarkerDatabase(at: first, marker: "first live")
        try createMarkerDatabase(at: second, marker: "second live")
        try createMarkerDatabase(at: firstPending, marker: "first restored")

        try DatabaseManager.test_applyPendingRestoreIfNeeded(databaseURL: first)

        XCTAssertEqual(try marker(at: first), "first restored")
        XCTAssertEqual(try marker(at: second), "second live")
        XCTAssertFalse(FileManager.default.fileExists(atPath: secondPending.path))
    }

    func test_applyPendingRestoreIfNeeded_whenInstallMoveFails_rollsBackLiveAndKeepsPending() throws {
        let databaseURL = try makeURL(name: "promptly.sqlite")
        let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
        try createMarkerDatabase(at: databaseURL, marker: "original")
        try createMarkerDatabase(at: restoreURL, marker: "restored")
        let operations = FailingRestoreFileOperations(failMoveNumber: 2)

        XCTAssertThrowsError(try DatabaseManager.test_applyPendingRestoreIfNeeded(
            databaseURL: databaseURL,
            fileOperations: operations
        ))

        XCTAssertEqual(try marker(at: databaseURL), "original")
        XCTAssertEqual(try marker(at: restoreURL), "restored")
    }

    func test_applyPendingRestoreIfNeeded_whenAnyMoveFails_rollsBackEveryCompletedMove() throws {
        for failingMove in 1...6 {
            let directory = try makeURL(name: "failure-\(failingMove)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let databaseURL = directory.appendingPathComponent("promptly.sqlite")
            let restoreURL = DatabaseManager.test_restoreURL(for: databaseURL)
            try createMarkerDatabase(at: databaseURL, marker: "original")
            try createMarkerDatabase(at: restoreURL, marker: "restored")
            try Data().write(to: URL(fileURLWithPath: databaseURL.path + "-wal"))
            try Data().write(to: URL(fileURLWithPath: databaseURL.path + "-shm"))
            try Data("pending-wal".utf8).write(to: URL(fileURLWithPath: restoreURL.path + "-wal"))
            try Data("pending-shm".utf8).write(to: URL(fileURLWithPath: restoreURL.path + "-shm"))

            XCTAssertThrowsError(try DatabaseManager.test_applyPendingRestoreIfNeeded(
                databaseURL: databaseURL,
                fileOperations: FailingRestoreFileOperations(failMoveNumber: failingMove)
            ))

            XCTAssertEqual(try marker(at: databaseURL), "original", "move \(failingMove)")
            XCTAssertEqual(try marker(at: restoreURL), "restored", "move \(failingMove)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: databaseURL.path + "-wal"))
            XCTAssertTrue(FileManager.default.fileExists(atPath: databaseURL.path + "-shm"))
            XCTAssertTrue(FileManager.default.fileExists(atPath: restoreURL.path + "-wal"))
            XCTAssertTrue(FileManager.default.fileExists(atPath: restoreURL.path + "-shm"))
        }
    }

    private func makeURL(name: String) throws -> URL {
        let directory = try XCTUnwrap(tempDirectoryURL)
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    private func createSourceDatabase(at url: URL, includeFolders: Bool, includePrompts: Bool) throws {
        let queue = try DatabaseQueue(path: url.path)
        try queue.write { db in
            if includeFolders {
                try db.create(table: Folder.databaseTableName) { table in
                    table.column("id", .text)
                }
            }

            if includePrompts {
                try db.create(table: Prompt.databaseTableName) { table in
                    table.column("id", .text)
                }
            }

            try db.create(table: "grdb_migrations") { table in
                table.column("identifier", .text).notNull().primaryKey()
            }
            try db.execute(sql: "INSERT INTO grdb_migrations(identifier) VALUES ('v1')")
        }
    }

    private func createMarkerDatabase(at url: URL, marker: String) throws {
        let queue = try DatabaseQueue(path: url.path)
        try queue.write { db in
            try db.create(table: "marker") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("name", .text).notNull()
            }

            try db.execute(sql: "INSERT INTO marker (name) VALUES (?)", arguments: [marker])
        }
    }

    private func createProductionDatabase(at url: URL) throws {
        let source = try TestDatabaseHelper.makeTestDatabase()
        let destination = try DatabaseQueue(path: url.path)
        try source.backup(to: destination)
    }

    private func marker(at url: URL) throws -> String? {
        let queue = try DatabaseQueue(path: url.path)
        return try queue.read { db in
            try String.fetchOne(db, sql: "SELECT name FROM marker LIMIT 1")
        }
    }
}
// swiftlint:enable type_body_length

private final class FailingRestoreFileOperations: RestoreFileOperations {
    private let base = DefaultRestoreFileOperations()
    private let failMoveNumbers: Set<Int>
    private let failCopy: Bool
    private let failRemove: Bool
    private var moveCount = 0

    init(failMoveNumber: Int) {
        failMoveNumbers = [failMoveNumber]
        failCopy = false
        failRemove = false
    }

    init(failMoveNumbers: Set<Int> = [], failCopy: Bool = false, failRemove: Bool = false) {
        self.failMoveNumbers = failMoveNumbers
        self.failCopy = failCopy
        self.failRemove = failRemove
    }

    func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
    func copyItem(at source: URL, to destination: URL) throws {
        if failCopy {
            try Data("partial".utf8).write(to: destination)
            throw CocoaError(.fileWriteUnknown)
        }
        try base.copyItem(at: source, to: destination)
    }
    func removeItem(at url: URL) throws {
        if failRemove { throw CocoaError(.fileWriteUnknown) }
        try base.removeItem(at: url)
    }

    func moveItem(at source: URL, to destination: URL) throws {
        moveCount += 1
        if failMoveNumbers.contains(moveCount) { throw CocoaError(.fileWriteUnknown) }
        try base.moveItem(at: source, to: destination)
    }

}
