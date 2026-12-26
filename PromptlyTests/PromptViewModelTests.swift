import XCTest
import GRDB
@testable import Promptly

// swiftlint:disable file_length
// swiftlint:disable type_body_length
@MainActor
final class PromptViewModelTests: XCTestCase {
    private var db: DatabaseQueue?
    private var repo: PromptRepository?
    private var observer: DatabaseObserver?

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        repo = PromptRepository(dbWriter: db)
        observer = DatabaseObserver(dbWriter: db)
    }

    override func tearDown() async throws {
        db = nil
        repo = nil
        observer = nil
    }

    func test_applySortOrder_name_sortsAscendingByName() throws {
        let sut = try makeSUT()
        let now = Date()
        sut.prompts = [
            Prompt(name: "Zulu", content: "1", createdAt: now, updatedAt: now),
            Prompt(name: "alpha", content: "2", createdAt: now, updatedAt: now),
            Prompt(name: "Bravo", content: "3", createdAt: now, updatedAt: now)
        ]

        sut.applySortOrder(.name)

        XCTAssertEqual(sut.prompts.map(\.name), ["alpha", "Bravo", "Zulu"])
    }

    func test_deleteSelected_removesPromptsAndClearsSelection() async throws {
        let repo = try XCTUnwrap(repo)
        let a = try await repo.create(name: "A", content: "A")
        let b = try await repo.create(name: "B", content: "B")
        _ = try await repo.create(name: "C", content: "C")

        let sut = try makeSUT()
        sut.selectedPromptIds = [a.id, b.id]
        sut.prompts = try await repo.fetchAll()

        await sut.deleteSelected()
        await sut.confirmDeletion()

        XCTAssertTrue(sut.selectedPromptIds.isEmpty)
        let all = try await repo.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.name, "C")
    }

    func test_movePrompts_updatesFolderAssociation() async throws {
        let db = try XCTUnwrap(db)
        let folderRepo = FolderRepository(dbWriter: db)
        let target = try await folderRepo.create(name: "Target")

        let repo = try XCTUnwrap(repo)
        let prompt = try await repo.create(name: "Movable", content: "Body")

        let sut = try makeSUT()
        await sut.movePrompts([prompt.id], toFolder: target.id)

        let moved = try await repo.fetchByFolder(target.id)
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(moved.first?.id, prompt.id)
    }

    func test_deletionModels_haveStableIdentityAndPreciseCopy() {
        let prompt = PendingDeletion.prompt(id: "p1", name: "Explain Swift")
        XCTAssertEqual(prompt.id, "prompt:p1")
        XCTAssertEqual(prompt, .prompt(id: "p1", name: "Explain Swift"))
        let prior = L10n.snapshot
        defer { L10n.apply(prior.preference, preferred: [prior.resolved.rawValue]) }
        L10n.apply(.english)
        XCTAssertEqual(prompt.message, "Delete “Explain Swift”? This cannot be undone.")

        let folder = PendingDeletion.folder(
            id: "f1",
            name: "Work",
            descendantFolderCount: 2,
            affectedPromptCount: 3
        )
        XCTAssertEqual(folder.id, "folder:f1")
        XCTAssertTrue(folder.message.contains("2 subfolders"))
        XCTAssertTrue(folder.message.contains("3 prompts will move to Unfiled"))
        XCTAssertTrue(folder.message.contains("This cannot be undone."))

        let error = UserFacingError.failed(.deletePrompt)
        XCTAssertEqual(error.id, "deletePrompt")
        XCTAssertEqual(error.title, "Prompt Wasn't Deleted")
        XCTAssertFalse(error.message.contains("SQLite"))
        L10n.apply(.simplifiedChinese)
        XCTAssertEqual(prompt.message, "删除“Explain Swift”？此操作无法撤销。")
        XCTAssertEqual(folder.message, "删除“Work”及其 2 个子分类？3 条提示词将移至“未分类”。此操作无法撤销。")
        XCTAssertEqual(error.title, "未能删除提示词")
        XCTAssertFalse(error.message.contains("SQLite"))
    }

    func test_promptDeletion_cancelDoesNotMutate() async throws {
        let prompt = Prompt(name: "Keep", content: "Body")
        var deleteCalls = 0
        let sut = try makeSUT(deletePromptsAction: { _ in deleteCalls += 1 })

        await sut.deletePrompt(prompt)
        sut.cancelDeletion()

        XCTAssertNil(sut.pendingDeletion)
        XCTAssertEqual(deleteCalls, 0)
    }

    func test_promptDeletion_failurePreservesTargetAndRetryRunsOnceAgain() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Retry Me", content: "Body")
        var deleteCalls = 0
        let sut = try makeSUT(deletePromptsAction: { _ in
            deleteCalls += 1
            if deleteCalls == 1 { throw Failure.expected }
        })

        await sut.deletePrompt(prompt)
        await sut.confirmDeletion()

        XCTAssertEqual(deleteCalls, 1)
        XCTAssertEqual(sut.pendingDeletion, .prompt(id: prompt.id, name: prompt.name))
        XCTAssertEqual(sut.userFacingError, .failed(.deletePrompt))

        await sut.retryDeletion()
        XCTAssertEqual(deleteCalls, 2)
        XCTAssertNil(sut.pendingDeletion)
        XCTAssertNil(sut.userFacingError)
    }

    func test_capturedDeletion_executesAfterPresentationDismissalAndRestoresOnFailure() async throws {
        enum Failure: Error { case expected }
        let approved = PendingDeletion.prompt(id: "approved", name: "Approved")
        var ids: [String] = []
        let sut = try makeSUT(deletePromptsAction: { captured in
            ids = captured
            throw Failure.expected
        })

        sut.cancelDeletion() // Simulates SwiftUI writing the alert item to nil first.
        await sut.confirmDeletion(approved)

        XCTAssertEqual(ids, ["approved"])
        XCTAssertEqual(sut.pendingDeletion, approved)
        XCTAssertEqual(sut.userFacingError, .failed(.deletePrompt))
    }

    func test_selectedDeletion_confirmUsesApprovedSnapshotWhenSelectionChanges() async throws {
        let first = Prompt(name: "First", content: "")
        let second = Prompt(name: "Second", content: "")
        let later = Prompt(name: "Later", content: "")
        var deletedIds: [String] = []
        let sut = try makeSUT(deletePromptsAction: { deletedIds = $0 })
        sut.prompts = [first, second, later]
        sut.selectedPromptIds = [first.id, second.id]

        await sut.deleteSelected()
        XCTAssertEqual(
            sut.pendingDeletion,
            .prompts(targets: [
                PromptDeletionTarget(id: first.id, name: first.name),
                PromptDeletionTarget(id: second.id, name: second.name)
            ])
        )
        sut.selectedPromptIds = [later.id]
        await sut.confirmDeletion()

        XCTAssertEqual(deletedIds, [first.id, second.id])
        XCTAssertEqual(sut.selectedPromptIds, [later.id])
    }

    func test_folderImpactFailure_preservesPreparationAndRetryRecomputes() async throws {
        enum Failure: Error { case expected }
        let folder = Folder(name: "Retry Folder")
        var calls = 0
        let sut = try makeSUT(folderImpactAction: { _ in
            calls += 1
            if calls == 1 { throw Failure.expected }
            return FolderDeletionImpact(descendantFolderCount: 1, affectedPromptCount: 2)
        })

        await sut.prepareFolderDeletion(folder)
        XCTAssertEqual(sut.pendingFolderPreparation, .init(id: folder.id, name: folder.name))
        XCTAssertEqual(sut.userFacingError, .failed(.deleteFolder))

        await sut.retryDeletion()
        XCTAssertEqual(calls, 2)
        XCTAssertNil(sut.pendingFolderPreparation)
        XCTAssertEqual(
            sut.pendingDeletion,
            .folder(id: folder.id, name: folder.name, descendantFolderCount: 1, affectedPromptCount: 2)
        )
    }

    func test_overlappingFolderPreparations_onlyLatestCompletionMayMutateState() async throws {
        let first = Folder(name: "First")
        let latest = Folder(name: "Latest")
        var continuations: [String: CheckedContinuation<FolderDeletionImpact, Error>] = [:]
        let sut = try makeSUT(folderImpactAction: { folderId in
            try await withCheckedThrowingContinuation { continuation in
                continuations[folderId] = continuation
            }
        })

        let firstTask = Task { await sut.prepareFolderDeletion(first) }
        await waitUntil { continuations[first.id] != nil }
        let latestTask = Task { await sut.prepareFolderDeletion(latest) }
        await waitUntil { continuations[latest.id] != nil }

        continuations[latest.id]?.resume(
            returning: FolderDeletionImpact(descendantFolderCount: 2, affectedPromptCount: 3)
        )
        await latestTask.value
        continuations[first.id]?.resume(
            returning: FolderDeletionImpact(descendantFolderCount: 9, affectedPromptCount: 9)
        )
        await firstTask.value

        XCTAssertEqual(
            sut.pendingDeletion,
            .folder(id: latest.id, name: latest.name, descendantFolderCount: 2, affectedPromptCount: 3)
        )
        XCTAssertNil(sut.pendingFolderPreparation)
        XCTAssertNil(sut.userFacingError)
    }

    func test_overlappingFolderPreparations_staleFailureCannotOverwriteLatestSuccess() async throws {
        enum Failure: Error { case expected }
        let first = Folder(name: "First")
        let latest = Folder(name: "Latest")
        var continuations: [String: CheckedContinuation<FolderDeletionImpact, Error>] = [:]
        let sut = try makeSUT(folderImpactAction: { folderId in
            try await withCheckedThrowingContinuation { continuation in
                continuations[folderId] = continuation
            }
        })

        let firstTask = Task { await sut.prepareFolderDeletion(first) }
        await waitUntil { continuations[first.id] != nil }
        let latestTask = Task { await sut.prepareFolderDeletion(latest) }
        await waitUntil { continuations[latest.id] != nil }

        continuations[latest.id]?.resume(
            returning: FolderDeletionImpact(descendantFolderCount: 0, affectedPromptCount: 1)
        )
        await latestTask.value
        continuations[first.id]?.resume(throwing: Failure.expected)
        await firstTask.value

        XCTAssertEqual(
            sut.pendingDeletion,
            .folder(id: latest.id, name: latest.name, descendantFolderCount: 0, affectedPromptCount: 1)
        )
        XCTAssertNil(sut.userFacingError)
    }

    func test_promptIntent_invalidatesInFlightFolderPreparation() async throws {
        let folder = Folder(name: "Folder")
        let prompt = Prompt(name: "Prompt", content: "")
        var continuation: CheckedContinuation<FolderDeletionImpact, Error>?
        let sut = try makeSUT(folderImpactAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })

        let folderTask = Task { await sut.prepareFolderDeletion(folder) }
        await waitUntil { continuation != nil }
        await sut.deletePrompt(prompt)
        continuation?.resume(
            returning: FolderDeletionImpact(descendantFolderCount: 4, affectedPromptCount: 5)
        )
        await folderTask.value

        XCTAssertEqual(sut.pendingDeletion, .prompt(id: prompt.id, name: prompt.name))
        XCTAssertNil(sut.pendingFolderPreparation)
        XCTAssertNil(sut.userFacingError)
    }

    func test_folderIntent_clearsPreviousPromptAndActionErrorDuringPreparation() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Prompt", content: "")
        let folder = Folder(name: "Folder")
        var continuation: CheckedContinuation<FolderDeletionImpact, Error>?
        let sut = try makeSUT(
            deletePromptsAction: { _ in throw Failure.expected },
            folderImpactAction: { _ in
                try await withCheckedThrowingContinuation { continuation = $0 }
            }
        )
        await sut.deletePrompt(prompt)
        await sut.confirmDeletion()
        XCTAssertNotNil(sut.userFacingError)

        let folderTask = Task { await sut.prepareFolderDeletion(folder) }
        await waitUntil { continuation != nil }

        XCTAssertNil(sut.pendingDeletion)
        XCTAssertNil(sut.userFacingError)
        XCTAssertEqual(sut.pendingFolderPreparation, .init(id: folder.id, name: folder.name))
        continuation?.resume(returning: .init(descendantFolderCount: 0, affectedPromptCount: 0))
        await folderTask.value
    }

    func test_oldConfirmationSuccess_cannotClearNewerDeletionIntent() async throws {
        let old = Prompt(name: "Old", content: "")
        let new = Prompt(name: "New", content: "")
        var continuation: CheckedContinuation<Void, Error>?
        let sut = try makeSUT(deletePromptsAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })
        await sut.deletePrompt(old)
        let confirmation = Task { await sut.confirmDeletion() }
        await waitUntil { continuation != nil }

        await sut.deletePrompt(new)
        continuation?.resume()
        await confirmation.value

        XCTAssertEqual(sut.pendingDeletion, .prompt(id: new.id, name: new.name))
        XCTAssertNil(sut.userFacingError)
    }

    func test_oldConfirmationFailure_cannotOverwriteNewerDeletionIntent() async throws {
        enum Failure: Error { case expected }
        let old = Prompt(name: "Old", content: "")
        let new = Prompt(name: "New", content: "")
        var continuation: CheckedContinuation<Void, Error>?
        let sut = try makeSUT(deletePromptsAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })
        await sut.deletePrompt(old)
        let confirmation = Task { await sut.confirmDeletion() }
        await waitUntil { continuation != nil }

        await sut.deletePrompt(new)
        continuation?.resume(throwing: Failure.expected)
        await confirmation.value

        XCTAssertEqual(sut.pendingDeletion, .prompt(id: new.id, name: new.name))
        XCTAssertNil(sut.userFacingError)
    }

    func test_dismissUserFacingError_clearsActionError() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Prompt", content: "")
        let sut = try makeSUT(deletePromptsAction: { _ in throw Failure.expected })
        await sut.deletePrompt(prompt)
        await sut.confirmDeletion()
        XCTAssertNotNil(sut.userFacingError)

        sut.dismissUserFacingError()

        XCTAssertNil(sut.userFacingError)
    }

    func test_successfulDuplicate_clearsPriorActionError() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Prompt", content: "")
        let sut = try makeSUT(deletePromptsAction: { _ in throw Failure.expected })
        await sut.deletePrompt(prompt)
        await sut.confirmDeletion()
        XCTAssertNotNil(sut.userFacingError)

        await sut.duplicatePrompt(prompt)

        XCTAssertNil(sut.userFacingError)
    }

    func test_newDeletionIntent_ignoresOlderDuplicateSuccess() async throws {
        let source = Prompt(name: "Source", content: "")
        let deletion = Prompt(name: "Delete", content: "")
        var continuation: CheckedContinuation<Void, Error>?
        let sut = try makeSUT(duplicateAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })
        let duplicate = Task { await sut.duplicatePrompt(source) }
        await waitUntil { continuation != nil }

        await sut.deletePrompt(deletion)
        continuation?.resume()
        await duplicate.value

        XCTAssertEqual(sut.pendingDeletion, .prompt(id: deletion.id, name: deletion.name))
        XCTAssertNil(sut.userFacingError)
    }

    func test_newDeletionIntent_ignoresOlderDuplicateFailure() async throws {
        enum Failure: Error { case expected }
        let source = Prompt(name: "Source", content: "")
        let deletion = Prompt(name: "Delete", content: "")
        var continuation: CheckedContinuation<Void, Error>?
        let sut = try makeSUT(duplicateAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })
        let duplicate = Task { await sut.duplicatePrompt(source) }
        await waitUntil { continuation != nil }

        await sut.deletePrompt(deletion)
        continuation?.resume(throwing: Failure.expected)
        await duplicate.value

        XCTAssertEqual(sut.pendingDeletion, .prompt(id: deletion.id, name: deletion.name))
        XCTAssertNil(sut.userFacingError)
    }

    func test_observationEmission_doesNotClearMutationError() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Visible", content: "")
        let sut = try makeSUT(
            deletePromptsAction: { _ in throw Failure.expected },
            observationProvider: { _ in
                AsyncThrowingStream { continuation in
                    continuation.yield([prompt])
                    continuation.finish()
                }
            }
        )
        await sut.deletePrompt(prompt)
        await sut.confirmDeletion()

        sut.startObserving(folderId: "folder")
        await waitUntil { sut.prompts.map(\.id) == [prompt.id] }

        XCTAssertEqual(sut.userFacingError, .failed(.deletePrompt))
        XCTAssertNil(sut.observationError)
    }

    func test_observationCancellation_isSilent() async throws {
        let sut = try makeSUT(observationProvider: { _ in
            AsyncThrowingStream { continuation in
                continuation.finish(throwing: CancellationError())
            }
        })

        sut.startObserving()
        await Task.yield()

        XCTAssertNil(sut.observationError)
    }

    func test_retryObservation_reusesFolderAndPreservesVisibleData() async throws {
        enum Failure: Error { case expected }
        let visible = Prompt(name: "Visible", content: "")
        var folders: [String?] = []
        let sut = try makeSUT(observationProvider: { folderId in
            folders.append(folderId)
            return AsyncThrowingStream { continuation in
                if folders.count == 1 {
                    continuation.finish(throwing: Failure.expected)
                } else {
                    continuation.yield([visible])
                    continuation.finish()
                }
            }
        })
        sut.prompts = [Prompt(name: "Previous", content: "")]

        sut.startObserving(folderId: "work")
        await waitUntil { sut.observationError != nil }
        XCTAssertEqual(sut.prompts.count, 1)
        sut.retryObservation()
        await waitUntil { sut.prompts.map(\.id) == [visible.id] }

        XCTAssertEqual(folders.compactMap { $0 }, ["work", "work"])
        XCTAssertNil(sut.observationError)
    }

    func test_replacedObservation_ignoresStaleYield() async throws {
        let stale = Prompt(name: "Stale", content: "")
        let latest = Prompt(name: "Latest", content: "")
        var streams: [AsyncThrowingStream<[Prompt], Error>.Continuation] = []
        let sut = try makeSUT(observationProvider: { _ in
            AsyncThrowingStream { streams.append($0) }
        })

        sut.startObserving(folderId: "first")
        await waitUntil { streams.count == 1 }
        sut.startObserving(folderId: "second")
        await waitUntil { streams.count == 2 }
        streams[1].yield([latest])
        await waitUntil { sut.prompts.map(\.id) == [latest.id] }
        streams[0].yield([stale])
        await Task.yield()

        XCTAssertEqual(sut.prompts.map(\.id), [latest.id])
    }

    func test_replacedObservation_ignoresStaleError() async throws {
        enum Failure: Error { case expected }
        var streams: [AsyncThrowingStream<[Prompt], Error>.Continuation] = []
        let sut = try makeSUT(observationProvider: { _ in
            AsyncThrowingStream { streams.append($0) }
        })

        sut.startObserving(folderId: "first")
        await waitUntil { streams.count == 1 }
        sut.startObserving(folderId: "second")
        await waitUntil { streams.count == 2 }
        streams[0].finish(throwing: Failure.expected)
        await Task.yield()

        XCTAssertNil(sut.observationError)
    }

    func test_folderDeletion_computesRecursiveImpactAndConfirmationDeletesOnce() async throws {
        let db = try XCTUnwrap(db)
        let folderRepo = FolderRepository(dbWriter: db)
        let root = try await folderRepo.create(name: "Root")
        let child = try await folderRepo.create(name: "Child", parentId: root.id)
        let grandchild = try await folderRepo.create(name: "Grandchild", parentId: child.id)
        let unrelated = try await folderRepo.create(name: "Other")
        let promptRepo = try XCTUnwrap(repo)
        _ = try await promptRepo.create(name: "Root Prompt", content: "", folderId: root.id)
        _ = try await promptRepo.create(name: "Deep Prompt", content: "", folderId: grandchild.id)
        _ = try await promptRepo.create(name: "Other Prompt", content: "", folderId: unrelated.id)
        var deletedIds: [String] = []
        let sut = try makeSUT(deleteFolderAction: { deletedIds.append($0.id) })

        await sut.prepareFolderDeletion(root)

        XCTAssertEqual(
            sut.pendingDeletion,
            .folder(id: root.id, name: "Root", descendantFolderCount: 2, affectedPromptCount: 2)
        )
        await sut.confirmDeletion()
        await sut.confirmDeletion()
        XCTAssertEqual(deletedIds, [root.id])
        XCTAssertNil(sut.pendingDeletion)
    }

    private func makeSUT(
        deletePromptsAction: PromptViewModel.DeletePromptsAction? = nil,
        deleteFolderAction: PromptViewModel.DeleteFolderAction? = nil,
        folderImpactAction: PromptViewModel.FolderImpactAction? = nil,
        observationProvider: PromptViewModel.ObservationProvider? = nil,
        duplicateAction: PromptViewModel.DuplicateAction? = nil
    ) throws -> PromptViewModel {
        PromptViewModel(
            promptRepo: try XCTUnwrap(repo),
            observer: try XCTUnwrap(observer),
            dbWriter: try XCTUnwrap(db),
            deletePromptsAction: deletePromptsAction,
            deleteFolderAction: deleteFolderAction,
            folderImpactAction: folderImpactAction,
            observationProvider: observationProvider,
            duplicateAction: duplicateAction
        )
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<1_000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Condition was not satisfied within 1,000 scheduler yields")
    }
}
// swiftlint:enable type_body_length
// swiftlint:enable file_length
