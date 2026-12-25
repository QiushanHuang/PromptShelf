import XCTest
import GRDB
@testable import Promptly

@MainActor
final class FolderRepositoryTests: XCTestCase {
    private var db: DatabaseQueue?
    private var repo: FolderRepository?

    private var sut: FolderRepository {
        get throws { try XCTUnwrap(repo) }
    }

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        repo = FolderRepository(dbWriter: db)
    }

    override func tearDown() async throws {
        db = nil
        repo = nil
    }

    func test_createFolder_insertsIntoDatabase() async throws {
        let folder = try await sut.create(name: "Work")
        XCTAssertEqual(folder.name, "Work")

        let all = try await sut.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.id, folder.id)
    }

    func test_deleteFolder_removesFromDatabase() async throws {
        let folder = try await sut.create(name: "Temp")
        try await sut.delete(folder)

        let all = try await sut.fetchAll()
        XCTAssertTrue(all.isEmpty)
    }

    func test_fetchRootFolders_excludesChildFolders() async throws {
        let parent = try await sut.create(name: "Parent")
        _ = try await sut.create(name: "Child", parentId: parent.id)

        let roots = try await sut.fetchRootFolders()
        XCTAssertEqual(roots.count, 1)
        XCTAssertEqual(roots.first?.name, "Parent")
    }

    func test_fetchChildren_returnsOnlyChildren() async throws {
        let parent = try await sut.create(name: "Parent")
        _ = try await sut.create(name: "Child A", parentId: parent.id)
        _ = try await sut.create(name: "Child B", parentId: parent.id)
        _ = try await sut.create(name: "Other")

        let children = try await sut.fetchChildren(of: parent.id)
        XCTAssertEqual(children.count, 2)
    }

    func test_deleteFolder_cascadesToChildren() async throws {
        let parent = try await sut.create(name: "Parent")
        _ = try await sut.create(name: "Child", parentId: parent.id)

        try await sut.delete(parent)

        let all = try await sut.fetchAll()
        XCTAssertTrue(all.isEmpty)
    }

    func test_promptCount_returnsCorrectCount() async throws {
        let db = try XCTUnwrap(db)
        let folder = try await sut.create(name: "Counted")
        let promptRepo = PromptRepository(dbWriter: db)
        _ = try await promptRepo.create(name: "P1", content: "C1", folderId: folder.id)
        _ = try await promptRepo.create(name: "P2", content: "C2", folderId: folder.id)

        let count = try await sut.promptCount(for: folder.id)
        XCTAssertEqual(count, 2)
    }

    func test_reorder_updatesSortOrder() async throws {
        let a = try await sut.create(name: "A")
        let b = try await sut.create(name: "B")
        let c = try await sut.create(name: "C")

        try await sut.reorder(ids: [c.id, a.id, b.id])

        let all = try await sut.fetchAll()
        XCTAssertEqual(all[0].id, c.id)
        XCTAssertEqual(all[1].id, a.id)
        XCTAssertEqual(all[2].id, b.id)
    }

    func test_fetch_byId_existing_returnsFolder() async throws {
        let folder = try await sut.create(name: "Existing")

        let fetched = try await sut.fetch(id: folder.id)
        XCTAssertEqual(fetched?.id, folder.id)
        XCTAssertEqual(fetched?.name, "Existing")
    }

    func test_fetch_byId_nonexistent_returnsNil() async throws {
        let fetched = try await sut.fetch(id: "missing-id")
        XCTAssertNil(fetched)
    }

    func test_update_updatesTimestamp() async throws {
        let created = try await sut.create(name: "Before")
        let originalUpdatedAt = created.updatedAt
        try? await Task.sleep(nanoseconds: 20_000_000)

        var updated = created
        updated.name = "After"
        try await sut.update(updated)

        let fetched = try await sut.fetch(id: created.id)
        XCTAssertEqual(fetched?.name, "After")
        XCTAssertTrue((fetched?.updatedAt ?? .distantPast) > originalUpdatedAt)
    }

    func test_count_returnsCorrectTotal() async throws {
        _ = try await sut.create(name: "One")
        _ = try await sut.create(name: "Two")
        _ = try await sut.create(name: "Three")

        let count = try await sut.count()
        XCTAssertEqual(count, 3)
    }

    func test_create_setsCorrectSortOrder_whenSiblingsExist() async throws {
        let parent = try await sut.create(name: "Parent")
        let first = try await sut.create(name: "Child 1", parentId: parent.id)
        let second = try await sut.create(name: "Child 2", parentId: parent.id)
        let third = try await sut.create(name: "Child 3", parentId: parent.id)

        XCTAssertEqual(first.sortOrder, 1)
        XCTAssertEqual(second.sortOrder, 2)
        XCTAssertEqual(third.sortOrder, 3)
    }
}
