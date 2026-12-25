import Foundation
import GRDB
import XCTest
@testable import Promptly

@MainActor
final class WorkspaceRefreshTests: XCTestCase {
    func test_hiddenEditsCoalesceUntilTheWindowReturnsAndInitialReadsConsumePendingWork() async {
        var refreshes = 0
        let gate = WorkspaceRefresh { refreshes += 1 }
        gate.invalidate()
        gate.setVisible(true)
        gate.willRead()
        await nextTurn()
        XCTAssertEqual(refreshes, 0)
        gate.setVisible(false)
        for _ in 0..<1_000 { gate.invalidate() }
        await nextTurn()
        XCTAssertEqual(refreshes, 0)
        gate.setVisible(true)
        gate.invalidate()
        await nextTurn()
        XCTAssertEqual(refreshes, 1)
        gate.setVisible(false)
        gate.setVisible(true)
        await nextTurn()
        XCTAssertEqual(refreshes, 1)
        gate.invalidate()
        gate.setVisible(false)
        await nextTurn()
        XCTAssertEqual(refreshes, 1)
        gate.setVisible(true)
        await nextTurn()
        XCTAssertEqual(refreshes, 2)
        gate.invalidate()
        gate.reset()
        await nextTurn()
        XCTAssertEqual(refreshes, 2)
        gate.willRead()
        gate.invalidate()
        await nextTurn()
        XCTAssertEqual(refreshes, 3)
    }

    func test_copyDoesNotWakeWorkspaceAndEditStillDoes() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repository = PromptRepository(dbWriter: db)
        var item = try await repository.create(name: "计划", content: "保留原文")
        let observer = DatabaseObserver(dbWriter: db)
        let initial = expectation(description: "workspace is observing")
        let updated = expectation(description: "edit is delivered")
        var notifications = 0
        let task = Task {
            let updates = observer.observeWorkspaceChanges().values(in: db)
            for try await _ in updates {
                notifications += 1
                if notifications == 1 { initial.fulfill() } else { updated.fulfill(); break }
            }
        }
        defer { task.cancel() }
        await fulfillment(of: [initial], timeout: 2)
        for _ in 0..<12 { try await repository.incrementUseCount(id: item.id) }
        await nextTurn()
        XCTAssertEqual(notifications, 1)
        let recent = try await repository.fetch(id: item.id)
        XCTAssertEqual(recent?.useCount, 12)
        item.content = "工作台修改"
        let changed = item
        try await db.write { db in
            try db.execute(sql: "UPDATE prompts SET content = ? WHERE id = ?", arguments: [changed.content, changed.id])
        }
        await fulfillment(of: [updated], timeout: 2)
        let store = WorkspaceStore(writer: db)
        let data = try await store.libraryJSON()
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any])
        let list = try XCTUnwrap(decoded["prompts"] as? [[String: Any]])
        XCTAssertEqual(list.first?["body"] as? String, "工作台修改")
    }

    func test_upgradeV4KeepsSavedPromptUsageDraftAndReference() async throws {
        let database = try DatabaseQueue()
        try DatabaseManager.migrator.migrate(database, upTo: "v4-workspace-drafts")
        let repo = PromptRepository(dbWriter: database)
        let saved = try await repo.create(name: "计划", content: "正文")
        try await repo.incrementUseCount(id: saved.id)
        let store = WorkspaceStore(writer: database)
        let uncommitted = WorkspaceDraft(original: WorkspacePrompt(saved), edited: WorkspacePrompt(saved))
        try await store.keepDraft(uncommitted)
        let entry = WorkspaceReference(
            id: "ref",
            title: "资料",
            kind: "tool",
            summary: "摘要",
            tags: ["标签"],
            note: "记录",
            prompt: "",
            links: [],
            steps: [],
            source: "",
            sourceAnchor: ""
        )
        try await store.saveReference(entry)
        try DatabaseManager.migrator.migrate(database)
        let after = try await repo.fetch(id: saved.id)
        let drafts = try await store.drafts()
        let refs = try await store.references()
        XCTAssertEqual(after?.useCount, 1)
        XCTAssertEqual(after?.content, "正文")
        XCTAssertEqual(drafts.first?.edited, uncommitted.edited)
        XCTAssertEqual(refs.first?.note, entry.note)
        let writes = try await database.write { db in
            let before = db.totalChangesCount
            try db.execute(sql: "UPDATE prompts SET useCount = 2")
            return db.totalChangesCount - before
        }
        XCTAssertEqual(writes, 1)
    }

    private func nextTurn() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }
}
