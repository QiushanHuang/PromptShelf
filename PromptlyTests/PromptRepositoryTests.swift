import XCTest
import GRDB
@testable import Promptly

@MainActor
final class PromptRepositoryTests: XCTestCase {
    private var db: DatabaseQueue?
    private var repo: PromptRepository?

    private var sut: PromptRepository {
        get throws { try XCTUnwrap(repo) }
    }

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        repo = PromptRepository(dbWriter: db)
    }

    override func tearDown() async throws {
        db = nil
        repo = nil
    }

    func test_createPrompt_insertsIntoDatabase() async throws {
        let prompt = try await sut.create(name: "Test", content: "Hello world")
        XCTAssertEqual(prompt.name, "Test")
        XCTAssertEqual(prompt.content, "Hello world")

        let fetched = try await sut.fetchAll()
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.id, prompt.id)
    }

    func test_fetchAll_returnsAllPrompts() async throws {
        _ = try await sut.create(name: "A", content: "Content A")
        _ = try await sut.create(name: "B", content: "Content B")
        _ = try await sut.create(name: "C", content: "Content C")

        let all = try await sut.fetchAll()
        XCTAssertEqual(all.count, 3)
    }

    func test_deletePrompt_removesFromDatabase() async throws {
        let prompt = try await sut.create(name: "Delete Me", content: "Temp")
        try await sut.delete(prompt)

        let all = try await sut.fetchAll()
        XCTAssertTrue(all.isEmpty)
    }

    func test_toggleFavorite_flipsBooleanValue() async throws {
        let prompt = try await sut.create(name: "Fav", content: "Content")
        XCTAssertFalse(prompt.isFavorite)

        try await sut.toggleFavorite(id: prompt.id)

        let favorites = try await sut.fetchFavorites()
        XCTAssertEqual(favorites.count, 1)
        let favorite = try XCTUnwrap(favorites.first)
        XCTAssertTrue(favorite.isFavorite)
    }

    func test_incrementUseCount_updatesCountAndTimestamp() async throws {
        let prompt = try await sut.create(name: "Counter", content: "Content")
        XCTAssertEqual(prompt.useCount, 0)

        try await sut.incrementUseCount(id: prompt.id)

        let fetched = try await sut.fetchAll()
        XCTAssertEqual(fetched.first?.useCount, 1)
        XCTAssertNotNil(fetched.first?.lastUsedAt)
    }

    func test_movePrompts_updatesFolder() async throws {
        let db = try XCTUnwrap(db)
        let folderRepo = FolderRepository(dbWriter: db)
        let folder = try await folderRepo.create(name: "Dest")
        let prompt = try await sut.create(name: "Movable", content: "Content")
        XCTAssertNil(prompt.folderId)

        try await sut.move(promptIds: [prompt.id], toFolder: folder.id)

        let moved = try await sut.fetchByFolder(folder.id)
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(moved.first?.id, prompt.id)
    }

    func test_bulkDelete_removesMultiplePrompts() async throws {
        let a = try await sut.create(name: "A", content: "A")
        let b = try await sut.create(name: "B", content: "B")
        _ = try await sut.create(name: "C", content: "C")

        try await sut.delete(ids: [a.id, b.id])

        let all = try await sut.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.name, "C")
    }

    func test_duplicate_createsACopy() async throws {
        let original = try await sut.create(name: "Original", content: "Content", tags: ["tag1"])
        let copy = try await sut.duplicate(original)

        XCTAssertNotEqual(original.id, copy.id)
        XCTAssertEqual(copy.name, L10n.isEnglish ? "Original (Copy)" : "Original（副本）")
        XCTAssertEqual(copy.content, "Content")

        let all = try await sut.fetchAll()
        XCTAssertEqual(all.count, 2)
    }

    func test_fetchRecent_respectsLimit() async throws {
        for i in 0..<5 {
            let prompt = try await sut.create(name: "P\(i)", content: "C\(i)")
            try await sut.incrementUseCount(id: prompt.id)
        }

        let recent = try await sut.fetchRecent(limit: 3)
        XCTAssertEqual(recent.count, 3)
    }

    func test_fetchUncategorized_returnsPromptsWithNilFolder() async throws {
        let db = try XCTUnwrap(db)
        let folderRepo = FolderRepository(dbWriter: db)
        let folder = try await folderRepo.create(name: "Folder")

        _ = try await sut.create(name: "Uncategorized", content: "A")
        _ = try await sut.create(name: "Categorized", content: "B", folderId: folder.id)

        let uncategorized = try await sut.fetchUncategorized()
        XCTAssertEqual(uncategorized.count, 1)
        XCTAssertEqual(uncategorized.first?.name, "Uncategorized")
        XCTAssertNil(uncategorized.first?.folderId)
    }

    func test_update_updatesTimestamp() async throws {
        let created = try await sut.create(name: "Original", content: "Content")
        let originalUpdatedAt = created.updatedAt

        try? await Task.sleep(nanoseconds: 20_000_000)

        var updated = created
        updated.name = "Updated"
        try await sut.update(updated)

        let fetched = try await sut.fetch(id: created.id)
        XCTAssertEqual(fetched?.name, "Updated")
        XCTAssertTrue((fetched?.updatedAt ?? .distantPast) > originalUpdatedAt)
    }

    func test_fetch_byId_nonexistent_returnsNil() async throws {
        let result = try await sut.fetch(id: "does-not-exist")
        XCTAssertNil(result)
    }

    func test_count_returnsCorrectTotal() async throws {
        _ = try await sut.create(name: "A", content: "A")
        _ = try await sut.create(name: "B", content: "B")

        let count = try await sut.count()
        XCTAssertEqual(count, 2)
    }

    func test_create_withFolderId_setsFolderAssociation() async throws {
        let db = try XCTUnwrap(db)
        let folderRepo = FolderRepository(dbWriter: db)
        let folder = try await folderRepo.create(name: "Folder")

        let prompt = try await sut.create(name: "In Folder", content: "Body", folderId: folder.id)
        XCTAssertEqual(prompt.folderId, folder.id)

        let fetched = try await sut.fetch(id: prompt.id)
        XCTAssertEqual(fetched?.folderId, folder.id)
    }

    func test_toggleFavorite_missingPrompt_throwsTypedNotFoundError() async throws {
        do {
            try await sut.toggleFavorite(id: "missing")
            XCTFail("Expected not-found error")
        } catch {
            XCTAssertEqual(error as? PromptRepositoryError, .notFound(id: "missing"))
        }
    }

    func test_incrementUseCount_missingPrompt_throwsTypedNotFoundError() async throws {
        do {
            try await sut.incrementUseCount(id: "missing")
            XCTFail("Expected not-found error")
        } catch {
            XCTAssertEqual(error as? PromptRepositoryError, .notFound(id: "missing"))
        }
    }

    func test_atomicMutations_preserveUnrelatedColumns() async throws {
        let prompt = try await sut.create(name: "Original", content: "Original body", tags: ["original"])
        var changed = prompt
        changed.name = "Changed elsewhere"
        changed.content = "Changed body"
        changed.tags = ["changed"]
        try await sut.update(changed)

        try await sut.toggleFavorite(id: prompt.id)
        try await sut.incrementUseCount(id: prompt.id)

        let fetchedPrompt = try await sut.fetch(id: prompt.id)
        let fetched = try XCTUnwrap(fetchedPrompt)
        XCTAssertEqual(fetched.name, "Changed elsewhere")
        XCTAssertEqual(fetched.content, "Changed body")
        XCTAssertEqual(fetched.tags, ["changed"])
        XCTAssertTrue(fetched.isFavorite)
        XCTAssertEqual(fetched.useCount, 1)
    }

    func test_concurrentIncrements_produceExactCount() async throws {
        let prompt = try await sut.create(name: "Counter", content: "Body")
        let repository = try sut

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<50 {
                group.addTask { @MainActor in
                    try await repository.incrementUseCount(id: prompt.id)
                }
            }
            try await group.waitForAll()
        }

        let fetchedPrompt = try await sut.fetch(id: prompt.id)
        let fetched = try XCTUnwrap(fetchedPrompt)
        XCTAssertEqual(fetched.useCount, 50)
    }

    func test_concurrentToggles_respectParity() async throws {
        let prompt = try await sut.create(name: "Favorite", content: "Body")
        let repository = try sut

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<51 {
                group.addTask { @MainActor in
                    try await repository.toggleFavorite(id: prompt.id)
                }
            }
            try await group.waitForAll()
        }

        let fetchedPrompt = try await sut.fetch(id: prompt.id)
        let fetched = try XCTUnwrap(fetchedPrompt)
        XCTAssertTrue(fetched.isFavorite)
    }

    func test_atomicMutations_updateExpectedTimestamps() async throws {
        let prompt = try await sut.create(name: "Timestamp", content: "Body")
        let database = try XCTUnwrap(db)
        let baseline = Date.distantPast
        try await database.write { db in
            try db.execute(
                sql: "UPDATE prompts SET updatedAt = ? WHERE id = ?",
                arguments: [baseline, prompt.id]
            )
        }

        try await sut.toggleFavorite(id: prompt.id)
        let toggledPrompt = try await sut.fetch(id: prompt.id)
        let toggled = try XCTUnwrap(toggledPrompt)
        XCTAssertGreaterThan(toggled.updatedAt, baseline)
        XCTAssertNil(toggled.lastUsedAt)

        try await sut.incrementUseCount(id: prompt.id)
        let incrementedPrompt = try await sut.fetch(id: prompt.id)
        let incremented = try XCTUnwrap(incrementedPrompt)
        let lastUsedAt = try XCTUnwrap(incremented.lastUsedAt)
        XCTAssertGreaterThanOrEqual(lastUsedAt, toggled.updatedAt)
        XCTAssertEqual(incremented.updatedAt, toggled.updatedAt)
        XCTAssertEqual(incremented.useCount, toggled.useCount + 1)
    }
}
