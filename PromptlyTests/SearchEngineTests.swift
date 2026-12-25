import SQLite3
import XCTest
import GRDB
@testable import Promptly

final class SearchEngineTests: XCTestCase {
    private var db: DatabaseQueue?
    private var engine: SearchEngine?

    private var sut: SearchEngine {
        get throws { try XCTUnwrap(engine) }
    }

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        engine = SearchEngine(dbWriter: db)
    }

    func test_substringRemainderWorksWhenIndexedMatchesExceedBindingLimit() async throws {
        let db = try XCTUnwrap(db)
        let names = (0..<20).map { "indexedalpha \($0)" }
        try await db.write { db in
            for name in names {
                var prompt = Prompt(name: name, content: "FTS match")
                try prompt.insert(db)
            }
            var fallback = Prompt(name: "unindexedalpha", content: "Substring only")
            try fallback.insert(db)
            _ = sqlite3_limit(db.sqliteConnection, SQLITE_LIMIT_VARIABLE_NUMBER, 12)
        }

        let results = try await sut.search(query: "indexedalpha", limit: 25)
        XCTAssertEqual(Set(results.dropLast().map(\.prompt.name)), Set(names))
        XCTAssertEqual(results.last?.prompt.name, "unindexedalpha")
        XCTAssertEqual(Set(results.map(\.id)).count, 21)
    }

    override func tearDown() async throws {
        db = nil
        engine = nil
    }

    func test_search_emptyQuery_returnsRecentPrompts() async throws {
        try await insertPrompt(name: "Recent", content: "Content")

        let results = try await sut.search(query: "")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.prompt.name, "Recent")
    }

    func test_search_matchingQuery_returnsFilteredResults() async throws {
        try await insertPrompt(name: "Code Review", content: "Review this code")
        try await insertPrompt(name: "Write Tests", content: "Unit testing guide")

        let results = try await sut.search(query: "review")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.prompt.name, "Code Review")
    }

    func test_search_prefixQuery_matchesPartialWords() async throws {
        try await insertPrompt(name: "Debugging Guide", content: "How to debug")

        let results = try await sut.search(query: "deb")
        XCTAssertFalse(results.isEmpty)
        XCTAssertEqual(results.first?.prompt.name, "Debugging Guide")
    }

    func test_search_noResults_returnsEmptyArray() async throws {
        try await insertPrompt(name: "Something", content: "Content")

        let results = try await sut.search(query: "zzzznonexistent")
        XCTAssertTrue(results.isEmpty)
    }

    func test_search_specialCharacters_doesNotCrash() async throws {
        try await insertPrompt(name: "Test", content: "Content")

        let results = try await sut.search(query: "\"quotes\" AND OR NOT (parens)")
        // Should not crash, may return empty
        XCTAssertNotNil(results)
    }

    func test_search_multipleResults_orderedByRelevance() async throws {
        try await insertPrompt(name: "Swift basics", content: "Learn Swift programming")
        try await insertPrompt(name: "Advanced Swift", content: "Swift generics and protocols")
        try await insertPrompt(name: "Python basics", content: "Learn Python programming")

        let results = try await sut.search(query: "swift")
        XCTAssertEqual(results.count, 2)
    }

    func test_search_respectsLimit() async throws {
        for i in 0..<25 {
            try await insertPrompt(name: "Item \(i)", content: "Content about testing \(i)")
        }

        let results = try await sut.search(query: "testing", limit: 5)
        XCTAssertLessThanOrEqual(results.count, 5)
    }

    func test_search_matchesContent() async throws {
        try await insertPrompt(name: "Generic Name", content: "This prompt is about kubernetes")

        let results = try await sut.search(query: "kubernetes")
        XCTAssertEqual(results.count, 1)
    }

    func test_search_withCyclicFolders_returnsResults() async throws {
        let db = try XCTUnwrap(db)
        try await db.write { db in
            var parent = Folder(name: "Parent")
            try parent.insert(db)

            var child = Folder(name: "Child", parentId: parent.id)
            try child.insert(db)

            parent.parentId = child.id
            try parent.update(db)

            var prompt = Prompt(name: "Cycle prompt", content: "cycle content", folderId: parent.id)
            try prompt.insert(db)
        }

        let results = try await sut.search(query: "cycle")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.prompt.name, "Cycle prompt")
        XCTAssertNotNil(results.first?.folderPath)
    }

    func test_search_matchesFolderName_includesPromptsInFolder() async throws {
        let db = try XCTUnwrap(db)
        try await db.write { db in
            var folder = Folder(name: "Engineering")
            try folder.insert(db)
            var prompt = Prompt(name: "Weekly Notes", content: "General", folderId: folder.id)
            try prompt.insert(db)
        }

        let results = try await sut.search(query: "engineer")

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.prompt.name, "Weekly Notes")
    }

    func test_search_whitespaceOnlyQuery_treatedAsEmpty() async throws {
        let db = try XCTUnwrap(db)
        try await db.write { db in
            var prompt = Prompt(name: "Recent", content: "Content", useCount: 5)
            try prompt.insert(db)
        }

        let results = try await sut.search(query: "   \n\t  ")

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.prompt.name, "Recent")
    }

    func test_search_folderNameMatch_hasLowerRank_thanFTSMatch() async throws {
        let db = try XCTUnwrap(db)
        try await db.write { db in
            var folder = Folder(name: "engineering")
            try folder.insert(db)

            var ftsPrompt = Prompt(name: "Engineering Doc", content: "contains keyword")
            try ftsPrompt.insert(db)

            var folderOnlyPrompt = Prompt(name: "General Notes", content: "no token", folderId: folder.id)
            try folderOnlyPrompt.insert(db)
        }

        let results = try await sut.search(query: "engineering", limit: 10)

        XCTAssertGreaterThanOrEqual(results.count, 2)
        let ftsResult = results.first(where: { $0.prompt.name == "Engineering Doc" })
        let folderResult = results.first(where: { $0.prompt.name == "General Notes" })
        XCTAssertNotNil(ftsResult)
        XCTAssertNotNil(folderResult)
        XCTAssertLessThan(ftsResult?.rank ?? .infinity, folderResult?.rank ?? -.infinity)
    }

    // MARK: - Short Query Fallback Tests

    func test_search_shortQuery_matchesViaLikeFallback() async throws {
        try await insertPrompt(name: "Effective Prompts", content: "Tips for effective prompting")
        try await insertPrompt(name: "Unrelated", content: "Nothing here")

        let results = try await sut.search(query: "ef")
        XCTAssertFalse(results.isEmpty, "Short query 'ef' should match via LIKE fallback")
        XCTAssertTrue(
            results.contains(where: { $0.prompt.name == "Effective Prompts" }),
            "Should find 'Effective Prompts' for query 'ef'"
        )
    }

    func test_search_shortQuery_doesNotDuplicate() async throws {
        try await insertPrompt(name: "Test Prompt", content: "test content")

        let results = try await sut.search(query: "te")
        let ids = results.map(\.prompt.id)
        XCTAssertEqual(ids.count, Set(ids).count, "Results should not contain duplicates")
    }

    func test_search_singleCharQuery_returnsLikeMatches() async throws {
        try await insertPrompt(name: "X-ray vision", content: "See through walls")
        try await insertPrompt(name: "Yoga guide", content: "Stretching tips")

        let results = try await sut.search(query: "x")
        XCTAssertTrue(
            results.contains(where: { $0.prompt.name == "X-ray vision" }),
            "Single char query should match via LIKE fallback"
        )
    }

    // MARK: - Helpers

    @discardableResult
    private func insertPrompt(name: String, content: String) async throws -> Prompt {
        let db = try XCTUnwrap(db)
        let prompt = Prompt(name: name, content: content)
        try await db.write { db in
            var promptToInsert = prompt
            try promptToInsert.insert(db)
        }
        return prompt
    }
}
