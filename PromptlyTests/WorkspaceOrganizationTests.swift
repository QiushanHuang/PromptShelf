import GRDB
import XCTest
@testable import Promptly

@MainActor
final class WorkspaceOrganizationTests: XCTestCase {
    private func fixture() async throws -> WorkspaceStore {
        let db = try TestDatabaseHelper.makeTestDatabase()
        try await db.write { db in
            var source = Folder(id: "home", name: "常用指令")
            var dest = Folder(id: "work", name: "项目工作流")
            try source.insert(db)
            try dest.insert(db)
            var first = Prompt(id: "a", name: "a", content: "Body", folderId: "home", isFavorite: true)
            var second = Prompt(id: "b", name: "b", content: "Draft")
            try first.insert(db)
            try second.insert(db)
        }
        return WorkspaceStore(writer: db)
    }

    private var batch: [WorkspaceMove] {
        [WorkspaceMove(id: "a", from: "home", to: "work"), WorkspaceMove(id: "b", from: "", to: "work")]
    }

    func test_atomicBatchAndUndoDoNotReplaceEditedBodyOrPin() async throws {
        let store = try await fixture()
        try await store.move(batch)
        let moved = try await store.library()
        XCTAssertTrue(moved.prompts.allSatisfy { $0.folder == "work" })
        try await store.writer.write { db in
            try db.execute(sql: "UPDATE prompts SET content='Updated' WHERE id='a'")
        }
        try await store.move(batch.map { WorkspaceMove(id: $0.id, from: $0.to, to: $0.from) })
        let restored = try await store.library()
        XCTAssertEqual(restored.prompts.first?.folder, "home")
        XCTAssertEqual(restored.prompts.last?.folder, "")
        XCTAssertEqual(restored.prompts.first?.body, "Updated")
        XCTAssertEqual(restored.prompts.first?.pinned, true)
    }

    func test_lateConflictRollsBackFirstRowAndDoesNotOverwriteDraft() async throws {
        let store = try await fixture()
        let library = try await store.library()
        let second = try XCTUnwrap(library.prompts.first { $0.id == "b" })
        try await store.keepDraft(WorkspaceDraft(original: second, edited: second))
        do {
            try await store.move(batch)
            XCTFail("A draft must block the entire batch")
        } catch WorkspaceMoveError.staleSelection { }
        let unchanged = try await store.library()
        let drafts = try await store.drafts()
        XCTAssertEqual(unchanged.prompts, library.prompts)
        XCTAssertEqual(drafts.first?.edited, second)
        try await store.discardDraft("b")
        try await store.move([WorkspaceMove(id: "b", from: "", to: "home")])
        do {
            try await store.move(batch)
            XCTFail("A move in another window must not be clobbered")
        } catch WorkspaceMoveError.staleSelection { }
        let latest = try await store.library()
        XCTAssertTrue(latest.prompts.allSatisfy { $0.folder == "home" })
    }

    func test_rejectsInvalidBatchesAndMissingDestination() async throws {
        let store = try await fixture()
        let edits = batch
        for invalid in [[], edits + edits, [WorkspaceMove(id: "a", from: "home", to: "home")]] {
            do {
                try await store.move(invalid)
                XCTFail("Bad input must not be written")
            } catch WorkspaceMoveError.invalidBatch { }
        }
        do {
            try await store.move([WorkspaceMove(id: "a", from: "home", to: "gone")])
            XCTFail("Missing folder must not be written")
        } catch WorkspaceMoveError.missingFolder { }
        for error in [WorkspaceMoveError.invalidBatch, .missingFolder, .staleSelection] {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }
}
