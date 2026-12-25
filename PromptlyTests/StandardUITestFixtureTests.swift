import XCTest
import GRDB
@testable import Promptly

@MainActor
final class StandardUITestFixtureTests: XCTestCase {
    func test_seed_createsVerifiableFixtureSearchableBySharedDatabaseWriter() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        try await db.write { database in
            try StandardUITestFixture.seed(in: database)
            try StandardUITestFixture.verify(in: database)
        }

        let results = try await SearchEngine(dbWriter: db).search(query: StandardUITestFixture.promptName)

        XCTAssertEqual(results.map(\.id), [StandardUITestFixture.promptID])
        XCTAssertEqual(results.first?.prompt.content, StandardUITestFixture.promptContent)
        XCTAssertEqual(results.first?.prompt.folderId, StandardUITestFixture.childFolderID)
    }

    func test_seed_repairsChangedFixtureValues() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        try await db.write { database in
            var changedPrompt = Prompt(
                id: StandardUITestFixture.promptID,
                name: "Wrong",
                content: "Wrong",
                folderId: nil
            )
            try changedPrompt.insert(database)
            try StandardUITestFixture.seed(in: database)
            try StandardUITestFixture.verify(in: database)
        }
    }
}
