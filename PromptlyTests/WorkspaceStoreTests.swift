import GRDB
import XCTest
@testable import Promptly

@MainActor
final class WorkspaceStoreTests: XCTestCase {
    func testWorkspaceWritesAreVisibleToExistingRepositoryAndPreserveUsage() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let store = WorkspaceStore(writer: database)
        let repository = PromptRepository(dbWriter: database)
        let first = try await store.save(makePrompt(id: "prompt", title: "Original"), original: nil)
        try await repository.incrementUseCount(id: first.id)
        try await repository.toggleFavorite(id: first.id)

        let edited = try await store.save(makePrompt(id: first.id, title: "Edited"), original: first)
        let found = try await repository.fetch(id: first.id)
        let stored = try XCTUnwrap(found)
        XCTAssertEqual(edited.title, "Edited")
        XCTAssertEqual(stored.name, "Edited")
        XCTAssertEqual(stored.useCount, 1)
        XCTAssertTrue(stored.isFavorite)

        do {
            _ = try await store.save(makePrompt(id: first.id, title: "Stale"), original: first)
            XCTFail("An old draft must not overwrite newly edited content")
        } catch WorkspaceStoreError.changedPrompt { }
        let library = try await store.library()
        XCTAssertEqual(library.prompts.map(\.title), ["Edited"])
    }

    func testRecoverDraftAfterReopeningAndClearOnlyAfterSuccessfulSave() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let store = WorkspaceStore(writer: db)
        let original = try await store.save(makePrompt(id: "p", title: "Original"), original: nil)
        let edited = makePrompt(id: original.id, title: "Draft")
        try await store.keepDraft(WorkspaceDraft(original: original, edited: edited))
        let reopened = WorkspaceStore(writer: db)
        let drafts = try await reopened.drafts()
        XCTAssertEqual(drafts.first?.edited, edited)
        let repository = PromptRepository(dbWriter: db)
        let prompt = try await repository.fetch(id: original.id)
        XCTAssertEqual(prompt?.name, "Original")
        let invalid = makePrompt(id: original.id, title: "Draft", folder: "missing")
        do {
            _ = try await reopened.save(invalid, original: original)
            XCTFail("Invalid category must not clear a draft")
        } catch WorkspaceStoreError.invalidRecord { }
        let afterFailure = try await reopened.drafts()
        XCTAssertEqual(afterFailure.first?.edited.title, "Draft")
        _ = try await reopened.save(edited, original: original)
        let remaining = try await reopened.drafts()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testAutosaveAdvancesOnlyTheEditedBaselineAndKeepsConflictForRecovery() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let store = WorkspaceStore(writer: database)
        let first = try await store.save(makePrompt(id: "one", title: "First"), original: nil)
        let other = makePrompt(id: "two", title: "")
        try await store.keepDraft(WorkspaceDraft(original: other, edited: other))
        let second = makePrompt(id: "one", title: "Second")
        try await store.keepDraft(WorkspaceDraft(original: first, edited: second))
        let baseline = try await store.save(second, original: first)
        let continued = makePrompt(id: "one", title: "Third")
        try await store.keepDraft(WorkspaceDraft(original: baseline, edited: continued))
        let remote = makePrompt(id: "one", title: "Other window")
        _ = try await store.save(remote, original: baseline, syncPin: true)
        do {
            _ = try await store.save(continued, original: baseline)
            XCTFail("Concurrent edits must not be overwritten")
        } catch WorkspaceStoreError.changedPrompt { }
        let reopened = WorkspaceStore(writer: database)
        let drafts = try await reopened.drafts()
        XCTAssertEqual(drafts.map(\.edited), [other, continued])
        XCTAssertEqual(drafts.last?.original, baseline)
        let library = try await reopened.library()
        XCTAssertEqual(library.prompts.map(\.title), ["Other window"])
    }

    func testNativeEditorMergesPinAndUsageButPreservesOtherWindowDraft() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let store = WorkspaceStore(writer: db)
        let original = try await store.save(makePrompt(id: "p", title: "Original"), original: nil)
        let changed = WorkspacePrompt(
            id: "p",
            title: "Updated",
            body: "Body",
            folder: "",
            tags: "",
            pinned: true,
            updated: ""
        )
        try await store.keepDraft(WorkspaceDraft(original: original, edited: original))
        let repository = PromptRepository(dbWriter: db)
        try await repository.incrementUseCount(id: original.id)
        _ = try await store.save(changed, original: original, syncPin: true)
        let current = try await repository.fetch(id: original.id)
        XCTAssertEqual(current?.useCount, 1)
        XCTAssertNotNil(current?.pinOrder)
        let drafts = try await store.drafts()
        XCTAssertEqual(drafts.count, 1)
        do {
            try await store.deletePrompt(original)
            XCTFail("Stale delete must preserve the current document")
        } catch WorkspaceStoreError.changedPrompt { }
        try await store.discardDraft("p")
        let cleared = try await store.drafts()
        XCTAssertTrue(cleared.isEmpty)
        try await store.deletePrompt(changed)
        let result = try await store.library()
        XCTAssertTrue(result.prompts.isEmpty)
    }

    func testImportRollsBackWholeBatchOnInvalidFolder() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let store = WorkspaceStore(writer: database)
        do {
            _ = try await store.importPrompts([
                makePrompt(id: "first", title: "Valid"),
                makePrompt(id: "second", title: "Invalid", folder: "missing")
            ])
            XCTFail("A batch with an invalid folder must fail")
        } catch WorkspaceStoreError.invalidRecord { }
        let result = try await store.library()
        XCTAssertTrue(result.prompts.isEmpty)

        let folder = try await store.saveFolder(id: nil, name: "Imported", parent: nil)
        _ = try await store.importPrompts([makePrompt(id: "first", title: "Valid", folder: folder.id)])
        let saved = try await store.library()
        XCTAssertEqual(saved.prompts.first?.folder, folder.id)
    }

    func testReferencesPersistAndSeedDoesNotOverwriteUserEdits() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let store = WorkspaceStore(writer: database)
        let seed = makeReference(id: "entry:one", title: "Bundled")
        try await store.seedReferences([seed])
        try await store.saveReference(makeReference(id: seed.id, title: "Edited"))
        try await store.saveReference(makeReference(id: "user", title: "New skill"))
        let reopened = WorkspaceStore(writer: database)
        try await reopened.seedReferences([seed])

        let titles = try await reopened.references().map(\.title)
        XCTAssertEqual(titles, ["Edited", "New skill"])
    }

    private func makePrompt(id: String, title: String, folder: String = "") -> WorkspacePrompt {
        WorkspacePrompt(id: id, title: title, body: "Body", folder: folder, tags: "", pinned: false, updated: "")
    }

    private func makeReference(id: String, title: String) -> WorkspaceReference {
        WorkspaceReference(
            id: id,
            title: title,
            kind: "skill",
            summary: "",
            tags: [],
            note: "",
            prompt: "",
            links: [],
            steps: [],
            source: "",
            sourceAnchor: ""
        )
    }
}
