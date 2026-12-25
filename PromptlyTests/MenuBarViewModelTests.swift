import XCTest
import GRDB
@testable import Promptly

@MainActor
final class MenuBarViewModelTests: XCTestCase {
    private var db: DatabaseQueue?
    private var searchEngine: SearchEngine?
    private var observer: DatabaseObserver?

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        searchEngine = SearchEngine(dbWriter: db)
        observer = DatabaseObserver(dbWriter: db)
    }

    override func tearDown() async throws {
        db = nil
        searchEngine = nil
        observer = nil
    }

    func test_search_withMatchingQuery_updatesResults() async throws {
        let db = try XCTUnwrap(db)
        try await db.write { db in
            var prompt = Prompt(name: "Searchable", content: "Test content")
            try prompt.insert(db)
        }

        let sut = try makeSUT()
        sut.searchQuery = "Searchable"

        sut.search()

        let success = await eventually {
            sut.searchResults.count == 1 && sut.searchResults.first?.prompt.name == "Searchable"
        }
        XCTAssertTrue(success)
        XCTAssertEqual(
            sut.searchState,
            .completed(query: "Searchable", resultIDs: [try XCTUnwrap(sut.searchResults.first?.id)])
        )
    }

    func test_search_cancelsPreviousTask_whenQueryChangesRapidly() async throws {
        let db = try XCTUnwrap(db)
        try await db.write { db in
            var first = Prompt(name: "Alpha", content: "A")
            var second = Prompt(name: "Beta", content: "B")
            try first.insert(db)
            try second.insert(db)
        }

        let gate = SleepGate()
        let sut = try makeSUT(sleep: { nanoseconds in
            await gate.sleep(nanoseconds)
        })

        sut.searchQuery = "Alpha"
        sut.search()

        sut.searchQuery = "Beta"
        sut.search()

        await gate.releaseNext()
        await gate.releaseNext()

        let success = await eventually {
            sut.searchResults.first?.prompt.name == "Beta"
        }
        XCTAssertTrue(success)
    }

    func test_startObserving_updatesFoldersAndFolderPromptCounts() async throws {
        let db = try XCTUnwrap(db)
        try await db.write { db in
            var folder = Folder(id: "folder-1", name: "Work", sortOrder: 1)
            try folder.insert(db)
            var prompt = Prompt(name: "In Folder", content: "Body", folderId: folder.id)
            try prompt.insert(db)
        }

        let sut = try makeSUT()
        sut.startObserving()

        let foldersUpdated = await eventually {
            sut.folders.contains(where: { $0.id == "folder-1" })
        }
        XCTAssertTrue(foldersUpdated)

        let countsUpdated = await eventually {
            sut.folderPromptCounts["folder-1"] == 1
        }
        XCTAssertTrue(countsUpdated)

        sut.stopObserving()
    }

    func test_searchFailure_preservesResultsAndRetryClearsErrorOnSuccess() async throws {
        enum Failure: Error { case expected }
        let visible = SearchResult(prompt: Prompt(name: "Visible", content: "Body"), rank: 1, folderPath: nil)
        var calls = 0
        let sut = try makeSUT(searchAction: { _ in
            calls += 1
            if calls == 1 { throw Failure.expected }
            return [visible]
        })
        sut.searchResults = [visible]

        sut.search()
        let failed = await eventually { sut.searchError != nil }
        XCTAssertTrue(failed)
        XCTAssertEqual(sut.searchState, .failed(query: ""))
        XCTAssertEqual(sut.searchResults.map(\.id), [visible.id])
        sut.retrySearch()

        let recovered = await eventually { sut.searchError == nil && calls == 2 }
        XCTAssertTrue(recovered)
        XCTAssertEqual(sut.searchResults.map(\.id), [visible.id])
    }

    func test_observationFailure_preservesVisibleStateAndRetryRecovers() async throws {
        enum Failure: Error { case expected }
        let visible = Prompt(name: "Visible", content: "Body")
        var calls = 0
        let sut = try makeSUT(observationProvider: {
            calls += 1
            return AsyncThrowingStream { continuation in
                if calls == 1 {
                    continuation.finish(throwing: Failure.expected)
                } else {
                    continuation.yield(.init(recentPrompts: [visible]))
                    continuation.finish()
                }
            }
        })
        sut.recentPrompts = [visible]

        sut.startObserving()
        let failed = await eventually { sut.observationError != nil }
        XCTAssertTrue(failed)
        XCTAssertEqual(sut.recentPrompts, [visible])
        sut.retryObservation()

        let recovered = await eventually { sut.observationError == nil && calls == 2 }
        XCTAssertTrue(recovered)
        XCTAssertEqual(sut.recentPrompts, [visible])
    }

    func test_promptActionFailure_exposesSanitizedErrorAndDismisses() async throws {
        enum Failure: Error { case expected }
        let sut = try makeSUT(toggleFavoriteAction: { _ in throw Failure.expected })

        await sut.toggleFavorite(Prompt(name: "Prompt", content: "Body"))

        XCTAssertEqual(sut.userFacingError, .failed(.toggleFavorite))
        XCTAssertFalse(sut.userFacingError?.message.contains("Failure") == true)
        sut.dismissUserFacingError()
        XCTAssertNil(sut.userFacingError)
    }

    func test_duplicateAndMoveFailures_mapToOperationSpecificErrors() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Prompt", content: "Body")
        let sut = try makeSUT(
            duplicateAction: { _ in throw Failure.expected },
            moveAction: { _, _ in throw Failure.expected }
        )

        await sut.duplicate(prompt)
        XCTAssertEqual(sut.userFacingError, .failed(.duplicatePrompt))

        await sut.move(promptIds: [prompt.id], to: "folder")
        XCTAssertEqual(sut.userFacingError, .failed(.movePrompt))
    }

    func test_olderActionCompletionCannotOverwriteNewerFailure() async throws {
        enum Failure: Error { case expected }
        var continuation: CheckedContinuation<Void, Error>?
        let prompt = Prompt(name: "Prompt", content: "Body")
        let sut = try makeSUT(
            duplicateAction: { _ in
                try await withCheckedThrowingContinuation { continuation = $0 }
            },
            moveAction: { _, _ in throw Failure.expected }
        )

        let older = Task { await sut.duplicate(prompt) }
        let ready = await eventually { continuation != nil }
        XCTAssertTrue(ready)
        await sut.move(promptIds: [prompt.id], to: "folder")
        continuation?.resume()
        await older.value

        XCTAssertEqual(sut.userFacingError, .failed(.movePrompt))
    }

    func test_olderActionFailureCannotOverwriteNewerSuccess() async throws {
        enum Failure: Error { case expected }
        var continuation: CheckedContinuation<Void, Error>?
        let prompt = Prompt(name: "Prompt", content: "Body")
        let sut = try makeSUT(
            duplicateAction: { _ in
                try await withCheckedThrowingContinuation { continuation = $0 }
            },
            moveAction: { _, _ in }
        )

        let older = Task { await sut.duplicate(prompt) }
        let ready = await eventually { continuation != nil }
        XCTAssertTrue(ready)
        await sut.move(promptIds: [prompt.id], to: "folder")
        continuation?.resume(throwing: Failure.expected)
        await older.value

        XCTAssertNil(sut.userFacingError)
    }

    func test_deletionDismissedAfterActionStarts_failureRetainsRetryTarget() async throws {
        enum Failure: Error { case expected }
        var continuation: CheckedContinuation<Void, Error>?
        let approved = PendingDeletion.prompt(id: "approved", name: "Approved")
        let sut = MenuBarDeletionController(deleteAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })
        sut.begin(approved)

        let deletion = Task { await sut.confirm(approved) }
        let started = await eventually { sut.isDeleting && continuation != nil }
        XCTAssertTrue(started)
        sut.dismiss() // Simulates SwiftUI writing nil after the button action began.
        continuation?.resume(throwing: Failure.expected)
        await deletion.value

        XCTAssertEqual(sut.pendingDeletion, approved)
        XCTAssertEqual(sut.error, .failed(.deletePrompt))
    }

    func test_deletionDismissedBeforeAction_clearsPresentationButCapturedActionStillRuns() async throws {
        var deletedIds: [String] = []
        let approved = PendingDeletion.prompt(id: "approved", name: "Approved")
        let sut = MenuBarDeletionController(deleteAction: { deletedIds = $0 })
        sut.begin(approved)

        sut.dismiss()
        XCTAssertNil(sut.pendingDeletion)
        await sut.confirm(approved)

        XCTAssertEqual(deletedIds, ["approved"])
        XCTAssertNil(sut.pendingDeletion)
    }

    func test_replacedObservation_ignoresStaleFailureAndCancellationIsSilent() async throws {
        enum Failure: Error { case expected }
        var streams: [AsyncThrowingStream<MenuBarSnapshot, Error>.Continuation] = []
        let sut = try makeSUT(observationProvider: {
            AsyncThrowingStream { streams.append($0) }
        })

        sut.startObserving()
        let firstReady = await eventually { streams.count == 1 }
        XCTAssertTrue(firstReady)
        sut.startObserving()
        let secondReady = await eventually { streams.count == 2 }
        XCTAssertTrue(secondReady)

        streams[0].finish(throwing: Failure.expected)
        await Task.yield()
        XCTAssertNil(sut.observationError)

        streams[1].finish(throwing: CancellationError())
        await Task.yield()
        XCTAssertNil(sut.observationError)
    }

    private func makeSUT(
        sleep: @escaping MenuBarViewModel.AsyncSleep = { _ in },
        searchAction: MenuBarViewModel.SearchAction? = nil,
        observationProvider: MenuBarViewModel.ObservationProvider? = nil,
        toggleFavoriteAction: MenuBarViewModel.PromptIDAction? = nil,
        duplicateAction: MenuBarViewModel.PromptAction? = nil,
        moveAction: MenuBarViewModel.MoveAction? = nil
    ) throws -> MenuBarViewModel {
        MenuBarViewModel(
            observer: try XCTUnwrap(observer),
            searchEngine: try XCTUnwrap(searchEngine),
            dbWriter: try XCTUnwrap(db),
            sleep: sleep,
            searchAction: searchAction,
            observationProvider: observationProvider,
            toggleFavoriteAction: toggleFavoriteAction,
            duplicateAction: duplicateAction,
            moveAction: moveAction
        )
    }

    private func eventually(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
        for _ in 0..<1_000 {
            if condition() {
                return true
            }
            await Task.yield()
        }
        return false
    }
}

private actor SleepGate {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var permits = 0

    func sleep(_ nanoseconds: UInt64) async {
        _ = nanoseconds
        if permits > 0 {
            permits -= 1
            return
        }
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func releaseNext() {
        guard !continuations.isEmpty else {
            permits += 1
            return
        }
        let continuation = continuations.removeFirst()
        continuation.resume()
    }
}
