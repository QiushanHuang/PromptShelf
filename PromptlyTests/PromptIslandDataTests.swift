import XCTest
import GRDB
@testable import Promptly

@MainActor
final class PromptIslandDataTests: XCTestCase {
    func test_pinsKeepSelectionOrderInsteadOfAlphabeticalOrder() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: db)
        let z = try await repo.create(name: "Zebra", content: "First pinned")
        let a = try await repo.create(name: "Apple", content: "Second pinned")
        try await repo.toggleFavorite(id: z.id)
        try await repo.toggleFavorite(id: a.id)
        let favorites = try await repo.fetchFavorites()
        XCTAssertEqual(favorites.map(\.id), [z.id, a.id])
        let results = try await SearchEngine(dbWriter: db).search(query: "")
        XCTAssertEqual(results.map(\.id), [z.id, a.id])
    }

    func test_libraryObservationRefreshesAfterEditingContentWithoutChangingRowCount() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: database)
        let prompt = try await repo.create(name: "Observed", content: "Before")
        let initial = expectation(description: "Observation registered")
        let change = expectation(description: "Prompt content edit delivered")
        let watcher = Task {
            var updates = DatabaseObserver(dbWriter: database)
                .observeLibraryChanges()
                .values(in: database)
                .makeAsyncIterator()
            _ = try await updates.next()
            initial.fulfill()
            _ = try await updates.next()
            change.fulfill()
        }
        defer { watcher.cancel() }
        await fulfillment(of: [initial], timeout: 3)
        try await database.write { db in
            try db.execute(sql: "UPDATE prompts SET content = ? WHERE id = ?", arguments: ["After", prompt.id])
        }
        await fulfillment(of: [change], timeout: 3)
        let results = try await SearchEngine(dbWriter: database).search(query: "After")
        XCTAssertEqual(results.map(\.id), [prompt.id])
    }

    func test_chineseSubstringIncludesMatchesAlongsideFTSResults() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: db)
        let direct = try await repo.create(name: "材料研究", content: "One")
        let middle = try await repo.create(name: "分析", content: "请帮我整理材料研究的方法")
        let tagged = try await repo.create(name: "标签", content: "Other", tags: ["材料研究资料"])
        let results = try await SearchEngine(dbWriter: db).search(query: "材料研究")
        XCTAssertEqual(Set(results.map(\.id)), Set([direct.id, middle.id, tagged.id]))
    }

    func test_literalPercentAndUnderscoreDoNotMatchEverything() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: db)
        let percent = try await repo.create(name: "50%", content: "percent")
        let underscore = try await repo.create(name: "a_b", content: "underscore")
        _ = try await repo.create(name: "Unrelated", content: "Something else")
        let search = SearchEngine(dbWriter: db)
        let percentResults = try await search.search(query: "%")
        let underscoreResults = try await search.search(query: "_")
        XCTAssertEqual(percentResults.map(\.id), [percent.id])
        XCTAssertEqual(underscoreResults.map(\.id), [underscore.id])
    }

    func test_folderCannotMoveUnderItsDescendant() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = FolderRepository(dbWriter: db)
        var parent = try await repo.create(name: "Parent")
        let child = try await repo.create(name: "Child", parentId: parent.id)
        parent.parentId = child.id
        do {
            try await repo.update(parent)
            XCTFail("A folder cycle must be rejected")
        } catch {
            let retained = try await repo.fetch(id: parent.id)
            XCTAssertNil(retained?.parentId)
        }
    }

    func test_folderManagerReordersSiblingsWithoutChangingOtherBranches() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = FolderRepository(dbWriter: db)
        let first = try await repo.create(name: "First")
        let second = try await repo.create(name: "Second")
        let child = try await repo.create(name: "Child", parentId: first.id)
        let otherChild = try await repo.create(name: "Other child", parentId: second.id)

        try await repo.moveAmongSiblings(id: second.id, by: -1)
        try await repo.moveAmongSiblings(id: second.id, by: -1)
        let roots = try await repo.fetchRootFolders()
        XCTAssertEqual(roots.map(\.id), [second.id, first.id])
        let retained = try await repo.fetchAll()
        XCTAssertEqual(retained.first(where: { $0.id == child.id })?.parentId, first.id)
        XCTAssertEqual(retained.first(where: { $0.id == otherChild.id })?.parentId, second.id)

        do {
            try await repo.moveAmongSiblings(id: "missing", by: 1)
            XCTFail("Moving an absent category must be reported")
        } catch PromptRepositoryError.notFound(let id) {
            XCTAssertEqual(id, "missing")
        }
    }

    func test_importPreservesParentAlreadyInLibrary() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let folders = FolderRepository(dbWriter: db)
        let root = try await folders.create(name: "Already here")
        let child = Folder(name: "Imported child", parentId: root.id)
        let service = ImportExportService(dbWriter: db)
        _ = try await service.importJSON(from: exportData(folders: [child], prompts: []))
        let imported = try await folders.fetch(id: child.id)
        XCTAssertEqual(imported?.parentId, root.id)
    }

    func test_importReplacementRejectsCycleWithExistingFoldersAtomically() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let folders = FolderRepository(dbWriter: db)
        var root = try await folders.create(name: "Root")
        let child = try await folders.create(name: "Child", parentId: root.id)
        root.parentId = child.id
        let prompt = Prompt(name: "Must not be imported", content: "Atomic")
        do {
            _ = try await ImportExportService(dbWriter: db).importJSON(
                from: exportData(folders: [root], prompts: [prompt]), duplicateHandling: .replace
            )
            XCTFail("Cross-import folder cycle must be rejected")
        } catch {
            let retained = try await folders.fetch(id: root.id)
            XCTAssertNil(retained?.parentId)
            let count = try await PromptRepository(dbWriter: db).count()
            XCTAssertEqual(count, 0)
        }
    }

    func test_importExportPreservesExplicitPinRanks() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let prompt = Prompt(name: "Pinned", content: "Keep order", isFavorite: true)
        let data = try exportData(folders: [], prompts: [prompt])
        var document = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var prompts = try XCTUnwrap(document["prompts"] as? [[String: Any]])
        prompts[0]["pinOrder"] = 7
        document["prompts"] = prompts
        let service = ImportExportService(dbWriter: db)
        _ = try await service.importJSON(from: JSONSerialization.data(withJSONObject: document))
        let exported = try await service.exportJSON()
        let restored = try XCTUnwrap(JSONSerialization.jsonObject(with: exported) as? [String: Any])
        let entries = try XCTUnwrap(restored["prompts"] as? [[String: Any]])
        XCTAssertEqual(entries.first?["pinOrder"] as? Int, 7)
    }

    func test_manualPinOrderSurvivesReopenAndUnpinKeepsContent() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: db)
        let a = try await repo.create(name: "A", content: "Keep A")
        let b = try await repo.create(name: "B", content: "Keep B")
        let c = try await repo.create(name: "C", content: "Keep C")
        for prompt in [a, b, c] { try await repo.toggleFavorite(id: prompt.id) }
        try await repo.movePinned(id: c.id, direction: -1)
        try await repo.movePinned(id: a.id, direction: -1)
        try await repo.movePinned(id: a.id, direction: 0)
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: location) }
        let reopened = try DatabaseQueue(path: location.path)
        try db.backup(to: reopened)
        let fresh = PromptRepository(dbWriter: reopened)
        let pins = try await fresh.fetchFavorites()
        XCTAssertEqual(pins.map(\.id), [a.id, c.id, b.id])
        try await fresh.toggleFavorite(id: c.id)
        let retained = try await fresh.fetch(id: c.id)
        XCTAssertEqual(retained?.content, "Keep C")
        XCTAssertNil(retained?.pinOrder)
        try await fresh.movePinned(id: c.id, direction: 1)
        try await fresh.toggleFavorite(id: c.id)
        let repinned = try await fresh.fetchFavorites()
        XCTAssertEqual(repinned.map(\.id), [a.id, b.id, c.id])
    }

    func test_editPreservesRankChangedWhileEditorWasOpen() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: db)
        let a = try await repo.create(name: "A", content: "First")
        let b = try await repo.create(name: "B", content: "Second")
        try await repo.toggleFavorite(id: a.id)
        try await repo.toggleFavorite(id: b.id)
        let loaded = try await repo.fetch(id: a.id)
        var editorCopy = try XCTUnwrap(loaded)
        try await repo.movePinned(id: a.id, direction: 1)
        editorCopy.content = "Edited"
        try await repo.update(editorCopy)
        let pins = try await repo.fetchFavorites()
        XCTAssertEqual(pins.map(\.id), [b.id, a.id])
        XCTAssertEqual(pins.last?.content, "Edited")
    }

    func test_legacyFavoriteImportsAndExtremeRankDoesNotOverflow() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let legacy = Prompt(name: "Legacy", content: "Old export", isFavorite: true)
        _ = try await ImportExportService(dbWriter: db).importJSON(
            from: exportData(folders: [], prompts: [legacy])
        )
        let repo = PromptRepository(dbWriter: db)
        let imported = try await repo.fetch(id: legacy.id)
        XCTAssertEqual(imported?.pinOrder, 0)
        try await db.write { db in
            try db.execute(sql: "UPDATE prompts SET pinOrder = ?", arguments: [Int.max])
        }
        let newer = try await repo.create(name: "New", content: "New pin")
        try await repo.toggleFavorite(id: newer.id)
        let pins = try await repo.fetchFavorites()
        XCTAssertEqual(pins.map(\.id), [legacy.id, newer.id])
        XCTAssertEqual(pins.map(\.pinOrder), [0, 1])
    }

    func test_missingPinAndMissingFolderParentFailWithoutMutation() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: db)
        do {
            try await repo.movePinned(id: "missing", direction: 1)
            XCTFail("Missing prompt must report failure")
        } catch { XCTAssertEqual(error as? PromptRepositoryError, .notFound(id: "missing")) }
        do {
            _ = try await FolderRepository(dbWriter: db).create(name: "Orphan", parentId: "missing")
            XCTFail("Missing parent must report failure")
        } catch { XCTAssertEqual(error as? FolderHierarchyError, .missingParent("missing")) }
        let folders = try await FolderRepository(dbWriter: db).fetchAll()
        XCTAssertTrue(folders.isEmpty)
    }

    private func exportData(folders: [Folder], prompts: [Prompt]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(ImportExportService.ExportSchema(
            schemaVersion: 1, exportedAt: Date(), folders: folders, prompts: prompts
        ))
    }

}
