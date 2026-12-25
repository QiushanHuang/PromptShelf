import GRDB
import XCTest
@testable import Promptly

final class PromptSearchIndexTests: XCTestCase {
    // Exercise the unmodified legacy triggers even after a later migration adopts this helper.
    private func legacyDatabase() throws -> DatabaseQueue {
        let queue = try DatabaseQueue(configuration: Configuration())
        try DatabaseManager.migrator.migrate(queue, upTo: "v4-workspace-drafts")
        return queue
    }

    private func updateDefinition(_ db: Database) throws -> String {
        try XCTUnwrap(String.fetchOne(
            db, sql: "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = '__prompt_fts_au'"
        ))
    }

    private func hits(_ term: String, in db: Database) throws -> [Int64] {
        try Int64.fetchAll(
            db,
            sql: "SELECT rowid FROM prompt_fts WHERE prompt_fts MATCH ? ORDER BY rowid",
            arguments: [term]
        )
    }

    func test_upgradePreservesRowsAndSkipsRetokenizingMetadataEvenWhenAllColumnsAreBound() throws {
        let queue = try legacyDatabase()
        try queue.write { db in
            var prompt = Prompt(id: "legacy", name: "Oldtitle", content: "Oldbody", tags: ["tagalpha"])
            try prompt.insert(db)
            let oldRows = try Row.fetchAll(db, sql: "SELECT rowid, * FROM prompts")
            let original = try updateDefinition(db)
            try PromptSearchIndex.installConditionalUpdates(db)
            let installed = try updateDefinition(db)
            XCTAssertNotEqual(original, installed)
            XCTAssertEqual(try Row.fetchAll(db, sql: "SELECT rowid, * FROM prompts"), oldRows)
            XCTAssertEqual(try hits("oldbody", in: db), [1])

            var previous = db.totalChangesCount
            try db.execute(sql: "UPDATE prompts SET useCount = useCount + 1, lastUsedAt = CURRENT_TIMESTAMP")
            XCTAssertEqual(db.totalChangesCount - previous, 1)
            var pinned = try XCTUnwrap(Prompt.fetchOne(db, key: prompt.id))
            pinned.isFavorite = true
            pinned.pinOrder = 2
            previous = db.totalChangesCount
            try pinned.update(db)
            XCTAssertEqual(db.totalChangesCount - previous, 1)
            XCTAssertEqual(try hits("tagalpha", in: db), [1])
            let version = try Int.fetchOne(db, sql: "PRAGMA schema_version")
            try PromptSearchIndex.installConditionalUpdates(db)
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA schema_version"), version)
        }
    }

    func test_incrementalIndexTracksEverySearchableFieldRowIDAndDeletion() throws {
        let queue = try TestDatabaseHelper.makeTestDatabase()
        try queue.write { db in
            try PromptSearchIndex.installConditionalUpdates(db)
            var prompt = Prompt(id: "sample", name: "oldtitle", content: "oldbody", tags: ["tagalpha"])
            try prompt.insert(db)
            XCTAssertEqual(try hits("oldtitle", in: db), [1])
            try db.execute(sql: "UPDATE prompts SET name = 'newtitle'")
            XCTAssertTrue(try hits("oldtitle", in: db).isEmpty)
            XCTAssertEqual(try hits("newtitle", in: db), [1])
            try db.execute(sql: "UPDATE prompts SET content = 'newbody'")
            XCTAssertTrue(try hits("oldbody", in: db).isEmpty)
            XCTAssertEqual(try hits("newbody", in: db), [1])
            try db.execute(sql: #"UPDATE prompts SET tagsJSON = '["tagbeta"]'"#)
            XCTAssertTrue(try hits("tagalpha", in: db).isEmpty)
            XCTAssertEqual(try hits("tagbeta", in: db), [1])
            try db.execute(sql: "UPDATE prompts SET rowid = 49")
            XCTAssertEqual(try hits("newbody", in: db), [49])
            try db.execute(sql: "INSERT INTO prompt_fts(prompt_fts, rank) VALUES('integrity-check', 1)")
            XCTAssertTrue(try prompt.delete(db))
            XCTAssertTrue(try hits("tagbeta", in: db).isEmpty)
            try db.execute(sql: "INSERT INTO prompt_fts(prompt_fts, rank) VALUES('integrity-check', 1)")
        }
    }

    func test_savepointRestoresOriginalTriggerWhenExternalContentCheckFailsAfterReplacement() throws {
        let queue = try legacyDatabase()
        try queue.write { db in
            try db.execute(sql: "INSERT INTO prompts(id, name, content) VALUES ('id', 'title', 'beforetoken')")
            // Intentionally remove one document from the synthetic index only.
            try db.execute(sql: """
                INSERT INTO prompt_fts(prompt_fts, rowid, name, content, tagsJSON)
                SELECT 'delete', rowid, name, content, tagsJSON FROM prompts
                """)
        }
        try queue.write { db in
            let original = try updateDefinition(db)
            let version = try Int.fetchOne(db, sql: "PRAGMA schema_version")
            XCTAssertTrue(try hits("beforetoken", in: db).isEmpty)
            XCTAssertThrowsError(try PromptSearchIndex.installConditionalUpdates(db)) { error in
                XCTAssertTrue(error is DatabaseError, "Expected FTS integrity error, got \(error)")
            }
            XCTAssertEqual(try updateDefinition(db), original)
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA schema_version"), version)
            try db.execute(sql: "INSERT INTO prompt_fts(prompt_fts) VALUES('rebuild')")
            try PromptSearchIndex.installConditionalUpdates(db)
            XCTAssertNotEqual(try updateDefinition(db), original)
            XCTAssertEqual(try hits("beforetoken", in: db), [1])
        }
    }

    func test_rejectsMissingOrModifiedDependenciesWithoutRepairingThem() throws {
        for invalidation in [
            "DROP TRIGGER __prompt_fts_ai",
            "DROP TRIGGER __prompt_fts_ad",
            "DROP TABLE prompt_fts",
            """
            DROP TRIGGER __prompt_fts_au;
            CREATE TRIGGER __prompt_fts_au AFTER UPDATE ON prompts BEGIN SELECT count(*) FROM prompt_fts; END
            """
        ] {
            let queue = try legacyDatabase()
            try queue.write { db in
                try db.execute(sql: invalidation)
                let original = try updateDefinition(db)
                XCTAssertThrowsError(try PromptSearchIndex.installConditionalUpdates(db)) { error in
                    guard case DatabaseRestoreError.invalidFullTextSearch = error else {
                        return XCTFail("Unexpected error: \(error)")
                    }
                }
                XCTAssertEqual(try updateDefinition(db), original)
            }
        }
    }

    func test_malformedRestoreSourceKeepsTypedMissingSchemaErrors() throws {
        let queue = try DatabaseQueue(configuration: Configuration())
        try queue.write { db in
            XCTAssertThrowsError(try PromptSearchIndex.installConditionalUpdates(db)) { error in
                guard case DatabaseRestoreError.missingRequiredTables = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
            try db.execute(sql: "CREATE TABLE prompts(id TEXT PRIMARY KEY)")
            XCTAssertThrowsError(try PromptSearchIndex.installConditionalUpdates(db)) { error in
                guard case DatabaseRestoreError.missingRequiredColumns = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
        }
    }
}
