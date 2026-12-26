import XCTest
import GRDB
@testable import Promptly

// swiftlint:disable file_length type_body_length
@MainActor
final class LauncherViewModelTests: XCTestCase {
    private var db: DatabaseQueue?
    private var repo: PromptRepository?
    private var engine: SearchEngine?
    private var settingsDefaults: UserDefaults?
    private var settingsSuiteName: String?

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        repo = PromptRepository(dbWriter: db)
        engine = SearchEngine(dbWriter: db)

        let suiteName = "LauncherViewModelTests-\(UUID().uuidString)"
        settingsSuiteName = suiteName
        settingsDefaults = UserDefaults(suiteName: suiteName)
        settingsDefaults?.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() async throws {
        if let settingsSuiteName {
            settingsDefaults?.removePersistentDomain(forName: settingsSuiteName)
        }
        db = nil
        repo = nil
        engine = nil
        settingsDefaults = nil
        settingsSuiteName = nil
    }

    func test_moveSelectionUp_atFirst_staysAtFirst() throws {
        let sut = try makeSUT()
        let prompt = Prompt(name: "A", content: "B")
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        sut.moveSelectionUp()

        XCTAssertEqual(sut.selectedResultId, prompt.id)
        XCTAssertEqual(sut.selectedIndex, 0)
    }

    func test_moveSelectionDown_atEnd_staysAtEnd() throws {
        let sut = try makeSUT()
        let prompt = Prompt(name: "A", content: "B")
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        sut.moveSelectionDown()

        XCTAssertEqual(sut.selectedResultId, prompt.id)
        XCTAssertEqual(sut.selectedIndex, 0)
    }

    func test_copySelected_withNoSelection_doesNothing() throws {
        let clipboard = ClipboardMock()
        let history = ClipboardHistoryMock()
        let pasteService = PasteServiceMock()
        let sut = try makeSUT(clipboard: clipboard, history: history, pasteService: pasteService)

        sut.copySelected()

        XCTAssertNil(clipboard.copiedText)
        XCTAssertTrue(history.recordedIds.isEmpty)
        XCTAssertTrue(pasteService.copiedAndPastedTexts.isEmpty)
    }

    func test_copySelected_incrementsUseCount_andCopiesText() async throws {
        let repo = try XCTUnwrap(repo)
        let prompt = try await repo.create(name: "Copy Me", content: "Content")

        let clipboard = ClipboardMock()
        let history = ClipboardHistoryMock()
        let sut = try makeSUT(clipboard: clipboard, history: history)
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        sut.copySelected()

        let updated = try await waitForPrompt(id: prompt.id)
        XCTAssertEqual(updated?.useCount, 1)
        XCTAssertEqual(clipboard.copiedText, "Content")
        XCTAssertEqual(history.recordedIds, [prompt.id])
    }

    func test_copyAndPasteSelected_callsDismissAndPasteService() async throws {
        let repo = try XCTUnwrap(repo)
        let prompt = try await repo.create(name: "Paste", content: "Paste Content")

        let pasteService = PasteServiceMock()
        let history = ClipboardHistoryMock()

        var dismissCount = 0

        let sut = try makeSUT(
            history: history,
            pasteService: pasteService
        )
        sut.onDismiss = { dismissCount += 1 }
        sut.onCopyDismiss = { XCTFail("Paste must not wait for the copy animation") }
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        sut.copyAndPasteSelected()

        let updated = try await waitForPrompt(id: prompt.id)
        XCTAssertEqual(updated?.useCount, 1)
        XCTAssertEqual(history.recordedIds, [prompt.id])
        XCTAssertEqual(pasteService.copiedAndPastedTexts, ["Paste Content"])
        XCTAssertEqual(dismissCount, 1)
    }

    func test_dismiss_clearsStateAndCallsCallback() throws {
        let sut = try makeSUT()
        let prompt = Prompt(name: "A", content: "B")
        sut.query = "abc"
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        var dismissCount = 0
        sut.onDismiss = { dismissCount += 1 }

        sut.dismiss()

        XCTAssertEqual(sut.query, "")
        XCTAssertTrue(sut.results.isEmpty)
        XCTAssertNil(sut.selectedResultId)
        XCTAssertEqual(dismissCount, 1)
    }

    func test_cleanup_clearsCallbacks() throws {
        let sut = try makeSUT()
        sut.onDismiss = {}
        sut.onCopyDismiss = {}
        sut.onEditPrompt = { _ in }

        sut.cleanup()

        XCTAssertNil(sut.onDismiss)
        XCTAssertNil(sut.onCopyDismiss)
        XCTAssertNil(sut.onEditPrompt)
    }

    func test_search_cancelsPreviousTask_whenNewSearchStarts() async throws {
        let repo = try XCTUnwrap(repo)
        _ = try await repo.create(name: "Alpha", content: "A")
        _ = try await repo.create(name: "Beta", content: "B")

        let gate = SleepGate()
        let sut = try makeSUT(sleep: { nanoseconds in
            await gate.sleep(nanoseconds)
        })

        sut.query = "Alpha"
        sut.search()

        sut.query = "Beta"
        sut.search()

        await gate.releaseNext()
        await gate.releaseNext()

        let success = await eventually {
            sut.results.first?.prompt.name == "Beta"
        }
        XCTAssertTrue(success)
    }

    // MARK: - Search Race Guard Tests

    func test_search_staleResultsNeverApplied_whenQueryChanges() async throws {
        let repo = try XCTUnwrap(repo)
        _ = try await repo.create(name: "First Match", content: "first")
        _ = try await repo.create(name: "Second Match", content: "second")

        let gate = SleepGate()
        let sut = try makeSUT(sleep: { nanoseconds in
            await gate.sleep(nanoseconds)
        })

        sut.query = "First"
        sut.search()

        sut.query = "Second"
        sut.search()

        await gate.releaseNext()
        await gate.releaseNext()

        let success = await eventually {
            !sut.results.isEmpty
        }
        XCTAssertTrue(success)
        XCTAssertTrue(
            sut.results.allSatisfy { $0.prompt.name.contains("Second") },
            "Only results matching the latest query should appear"
        )
    }

    // MARK: - Selection Stability Tests

    func test_search_preservesSelection_whenResultStillExists() async throws {
        let repo = try XCTUnwrap(repo)
        let prompt = try await repo.create(name: "Stable Prompt", content: "stable content")

        let sut = try makeSUT()
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        sut.query = "Stable"
        sut.search()

        let success = await eventually {
            !sut.results.isEmpty && sut.selectedResultId == prompt.id
        }
        XCTAssertTrue(success, "Selection should be preserved when the prompt still exists in results")
    }

    func test_search_selectsFirst_whenPreviousSelectionDisappears() async throws {
        let repo = try XCTUnwrap(repo)
        let promptA = try await repo.create(name: "Alpha Prompt", content: "alpha")
        let promptB = try await repo.create(name: "Beta Prompt", content: "beta")

        let sut = try makeSUT()
        sut.results = [
            SearchResult(prompt: promptA, rank: 0, folderPath: nil),
            SearchResult(prompt: promptB, rank: 1, folderPath: nil)
        ]
        sut.selectedResultId = promptA.id

        sut.query = "Beta"
        sut.search()

        let success = await eventually {
            sut.selectedResultId == promptB.id
        }
        XCTAssertTrue(success, "Selection should fall back to first result when previous selection is gone")
    }

    func test_moveSelection_navigatesByStableId() throws {
        let sut = try makeSUT()
        let promptA = Prompt(name: "A", content: "a")
        let promptB = Prompt(name: "B", content: "b")
        let promptC = Prompt(name: "C", content: "c")
        sut.results = [
            SearchResult(prompt: promptA, rank: 0, folderPath: nil),
            SearchResult(prompt: promptB, rank: 1, folderPath: nil),
            SearchResult(prompt: promptC, rank: 2, folderPath: nil)
        ]
        sut.selectedResultId = promptA.id

        sut.moveSelectionDown()
        XCTAssertEqual(sut.selectedResultId, promptB.id)

        sut.moveSelectionDown()
        XCTAssertEqual(sut.selectedResultId, promptC.id)

        sut.moveSelectionDown()
        XCTAssertEqual(sut.selectedResultId, promptC.id, "Should not go past the end")

        sut.moveSelectionUp()
        XCTAssertEqual(sut.selectedResultId, promptB.id)
    }

    func test_failedSearchHidesStaleResultsAndCannotCopyOrPasteThem() async throws {
        enum Failure: Error { case expected }
        let clipboard = ClipboardMock()
        let paste = PasteServiceMock()
        let sut = try makeSUT(clipboard: clipboard, pasteService: paste, searchAction: { _ in throw Failure.expected })
        let previous = Prompt(name: "Old result", content: "Do not copy")
        sut.results = [SearchResult(prompt: previous, rank: 0, folderPath: nil)]
        sut.selectedResultId = previous.id
        sut.query = "a different query"
        sut.search()
        await waitUntil { sut.searchError != nil }
        XCTAssertTrue(sut.visibleResults.isEmpty)
        sut.copySelected()
        sut.copyAndPasteSelected()
        XCTAssertNil(clipboard.copiedText)
        XCTAssertTrue(paste.copiedAndPastedTexts.isEmpty)
        sut.cleanup()
    }

    func test_searchFailure_preservesResultsAndRetryUsesCurrentQuery() async throws {
        enum Failure: Error { case expected }
        let previous = Prompt(name: "Visible", content: "Body")
        var queries: [String] = []
        let sut = try makeSUT(searchAction: { query in
            queries.append(query)
            throw Failure.expected
        })
        sut.results = [SearchResult(prompt: previous, rank: 0, folderPath: nil)]
        sut.query = "swift"

        sut.search()
        await waitUntil { sut.searchError != nil }

        XCTAssertEqual(sut.results.map(\.prompt.id), [previous.id])
        XCTAssertEqual(sut.searchError, .failed(.search))
        sut.retrySearch()
        await waitUntil { queries.count == 2 }
        XCTAssertEqual(queries, ["swift", "swift"])
    }

    func test_dismiss_ignoresLateSearchSuccess() async throws {
        let result = SearchResult(prompt: Prompt(name: "Late", content: ""), rank: 0, folderPath: nil)
        var continuation: CheckedContinuation<[SearchResult], Error>?
        let sut = try makeSUT(searchAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })
        sut.query = "late"
        sut.search()
        await waitUntil { continuation != nil }

        sut.dismiss()
        continuation?.resume(returning: [result])
        await Task.yield()

        XCTAssertEqual(sut.query, "")
        XCTAssertTrue(sut.results.isEmpty)
        XCTAssertNil(sut.selectedResultId)
        XCTAssertNil(sut.searchError)
    }

    func test_dismiss_ignoresLateSearchFailure() async throws {
        enum Failure: Error { case expected }
        var continuation: CheckedContinuation<[SearchResult], Error>?
        let sut = try makeSUT(searchAction: { _ in
            try await withCheckedThrowingContinuation { continuation = $0 }
        })
        sut.query = "late"
        sut.search()
        await waitUntil { continuation != nil }

        sut.dismiss()
        continuation?.resume(throwing: Failure.expected)
        await Task.yield()

        XCTAssertTrue(sut.results.isEmpty)
        XCTAssertNil(sut.searchError)
    }

    func test_copySuccess_useCountFailureRemainsNonblocking() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Copy", content: "Copied")
        let clipboard = ClipboardMock()
        let sut = try makeSUT(
            clipboard: clipboard,
            incrementUseCountAction: { _ in throw Failure.expected }
        )
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        sut.copySelected()
        await Task.yield()

        XCTAssertEqual(clipboard.copiedText, "Copied")
        XCTAssertNil(sut.searchError)
    }

    func test_copyAndPasteSuccess_useCountFailureStillDismissesAndPastes() async throws {
        enum Failure: Error { case expected }
        let prompt = Prompt(name: "Paste", content: "Pasted")
        let pasteService = PasteServiceMock()
        var dismissCount = 0
        let sut = try makeSUT(
            pasteService: pasteService,
            incrementUseCountAction: { _ in throw Failure.expected }
        )
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id
        sut.onDismiss = { dismissCount += 1 }

        sut.copyAndPasteSelected()
        await waitUntil { pasteService.copiedAndPastedTexts == ["Pasted"] }

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(pasteService.copiedAndPastedTexts, ["Pasted"])
    }

    func test_copyAndPaste_withoutPermission_copiesButKeepsLauncherOpenAndShowsGuidance() async throws {
        let prompt = Prompt(name: "Paste", content: "Copied only")
        let pasteService = PasteServiceMock()
        pasteService.outcome = .copiedOnly
        var dismissCount = 0
        let sut = try makeSUT(pasteService: pasteService)
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id
        sut.onDismiss = { dismissCount += 1 }

        sut.copyAndPasteSelected()
        await waitUntil { pasteService.requestedTexts == ["Copied only"] }

        XCTAssertEqual(pasteService.requestedTexts, ["Copied only"])
        XCTAssertEqual(dismissCount, 0)
        XCTAssertNotNil(sut.pasteFallbackError)
    }

    func test_copyAndPaste_permissionRevokedBeforeExecution_keepsLauncherOpenAndShowsGuidance() throws {
        let prompt = Prompt(name: "Paste", content: "Copy only")
        let clipboard = ClipboardMock()
        var trusted = true
        var delayedAction: (@MainActor @Sendable () -> Void)?
        let pasteService = PasteService(
            clipboard: clipboard,
            accessibilityPermissionChecker: { trusted },
            accessibilityPermissionRequester: {},
            schedulePaste: { delayedAction = $0 },
            simulatePasteHandler: { XCTFail("Paste must not be injected after permission is revoked") }
        )
        let sut = try makeSUT(clipboard: clipboard, pasteService: pasteService)
        var dismissCount = 0
        sut.onDismiss = { dismissCount += 1 }
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id

        sut.copyAndPasteSelected()
        trusted = false
        delayedAction?()

        XCTAssertEqual(clipboard.copiedText, "Copy only")
        XCTAssertEqual(dismissCount, 0)
        XCTAssertNotNil(sut.pasteFallbackError)
    }

    func test_dismiss_clearsCopyFeedbackImmediately() async throws {
        let gate = SleepGate()
        let sut = try makeSUT(sleep: { await gate.sleep($0) })
        selectFeedbackPrompt(in: sut, name: "First")
        sut.copySelected()
        let waiting = await gate.waitForPendingCount(1)
        XCTAssertTrue(waiting)
        XCTAssertTrue(sut.showCopyConfirmation)

        sut.dismiss()

        XCTAssertFalse(sut.showCopyConfirmation)
        await gate.releaseNext()
    }

    func test_copyRetainsTheSelectionUntilTheShelfFinishesClosing() async throws {
        let sut = try makeSUT(dismissAfterCopy: true, incrementUseCountAction: { _ in })
        let selected = selectFeedbackPrompt(in: sut, name: "Visible while closing")
        var closing = false
        var dismissed = false
        sut.onCopyDismiss = { closing = true }
        sut.onDismiss = { dismissed = true }
        sut.copySelected()
        await waitUntil { closing }
        XCTAssertFalse(dismissed)
        XCTAssertEqual(sut.selectedResultId, selected)
        XCTAssertFalse(sut.results.isEmpty)
        sut.dismiss()
        XCTAssertTrue(dismissed)
        XCTAssertTrue(sut.results.isEmpty)
    }

    func test_copy_dismissAndReopen_oldTimerCannotDismissNewPresentation() async throws {
        let gate = SleepGate()
        let sut = try makeSUT(dismissAfterCopy: true, sleep: { await gate.sleep($0) })
        var dismissCount = 0
        sut.onDismiss = { dismissCount += 1 }
        selectFeedbackPrompt(in: sut, name: "First")
        sut.copySelected()
        let waiting = await gate.waitForPendingCount(1)
        XCTAssertTrue(waiting)
        sut.dismiss()
        let newPromptID = selectFeedbackPrompt(in: sut, name: "Reopened")

        await gate.releaseNext()
        for _ in 0..<20 { await Task.yield() }

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(sut.selectedResultId, newPromptID)
        XCTAssertFalse(sut.showCopyConfirmation)
    }

    func test_cleanup_cancelsOldCopyTimerAndFeedback() async throws {
        let gate = SleepGate()
        let sut = try makeSUT(dismissAfterCopy: true, sleep: { await gate.sleep($0) })
        selectFeedbackPrompt(in: sut, name: "First")
        sut.copySelected()
        let waiting = await gate.waitForPendingCount(1)
        XCTAssertTrue(waiting)
        sut.cleanup()
        var newDismissCount = 0
        sut.onDismiss = { newDismissCount += 1 }
        let currentID = selectFeedbackPrompt(in: sut, name: "New presentation")

        await gate.releaseNext()
        for _ in 0..<20 { await Task.yield() }

        XCTAssertEqual(newDismissCount, 0)
        XCTAssertEqual(sut.selectedResultId, currentID)
        XCTAssertFalse(sut.showCopyConfirmation)
    }

    func test_newCopy_oldFeedbackTimerCannotClearNewConfirmation() async throws {
        let gate = SleepGate()
        let sut = try makeSUT(sleep: { await gate.sleep($0) })
        selectFeedbackPrompt(in: sut, name: "First")
        sut.copySelected()
        let firstWaiting = await gate.waitForPendingCount(1)
        XCTAssertTrue(firstWaiting)
        selectFeedbackPrompt(in: sut, name: "Second")
        sut.copySelected()
        let secondWaiting = await gate.waitForPendingCount(2)
        XCTAssertTrue(secondWaiting)

        await gate.releaseNext()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(sut.showCopyConfirmation)

        await gate.releaseNext()
        await waitUntil { !sut.showCopyConfirmation }
    }

    func test_presentationDidOpen_advancesGenerationAndCancelsPreviousFeedback() async throws {
        let gate = SleepGate()
        let sut = try makeSUT(dismissAfterCopy: true, sleep: { await gate.sleep($0) })
        var dismissCount = 0
        sut.onDismiss = { dismissCount += 1 }
        sut.presentationDidOpen()
        let firstGeneration = sut.presentationGeneration
        selectFeedbackPrompt(in: sut, name: "First")
        sut.copySelected()
        let waiting = await gate.waitForPendingCount(1)
        XCTAssertTrue(waiting)

        sut.presentationDidOpen()
        let nextPromptID = selectFeedbackPrompt(in: sut, name: "Reopened without explicit dismiss")
        await gate.releaseNext()
        for _ in 0..<20 { await Task.yield() }

        XCTAssertGreaterThan(sut.presentationGeneration, firstGeneration)
        XCTAssertEqual(sut.selectedResultId, nextPromptID)
        XCTAssertEqual(dismissCount, 0)
        XCTAssertFalse(sut.showCopyConfirmation)
    }

    @discardableResult
    private func selectFeedbackPrompt(in sut: LauncherViewModel, name: String) -> String {
        let prompt = Prompt(name: name, content: "Text for \(name)")
        sut.results = [SearchResult(prompt: prompt, rank: 0, folderPath: nil)]
        sut.selectedResultId = prompt.id
        return prompt.id
    }

    func test_notchQuickCopyUsesFilteredOrderAndOriginalEnglishBody() throws {
        let clipboard = ClipboardMock()
        let history = ClipboardHistoryMock()
        let sut = try makeSUT(clipboard: clipboard, history: history, incrementUseCountAction: { _ in })
        defer { sut.cleanup() }
        sut.results = [
            Prompt(id: "w", name: "项目", content: "项目正文", folderId: "work"),
            Prompt(id: "a", name: "规划", content: "中文内容", folderId: "main", isFavorite: true),
            Prompt(id: "b", name: "复述目标", content: "Keep this in English.", folderId: "child", tags: ["U1", "英文"])
        ].map { SearchResult(prompt: $0, rank: 0, folderPath: nil) }
        sut.refreshNotchFolders([
            Folder(id: "main", name: "常用指令"),
            Folder(id: "child", name: "目标与规划", parentId: "main"),
            Folder(id: "work", name: "项目工作流")
        ])
        XCTAssertEqual(sut.selectedResultId, "a")
        sut.copyNotchResult(at: 1)
        XCTAssertEqual(clipboard.copiedText, "Keep this in English.")
        sut.selectNotchTopic("child")
        XCTAssertEqual(sut.lookupContext.folderID, "child")
        sut.copyNotchResult(at: 1)
        sut.selectNotchScope(.pinned)
        XCTAssertNil(sut.selectedResult)
        sut.copyNotchResult(at: 0)
        XCTAssertEqual(history.recordedIds, ["b"])
        sut.selectNotchRoot("work")
        XCTAssertEqual(sut.selectedResultId, "w")
        sut.copyNotchResult(at: 0)
        XCTAssertEqual(clipboard.copiedText, "项目正文")
        sut.search()
        sut.copyNotchResult(at: 0)
        sut.dismiss()
        XCTAssertEqual(history.recordedIds, ["b", "w"])
        XCTAssertNil(sut.notchNavigation)
    }

    func test_notchQueryChangeResetsOldSelectionButRefreshingTheSameQueryKeepsIt() async throws {
        let entries = [
            Prompt(id: "previous", name: "方法", content: "U3", folderId: "common"),
            Prompt(id: "best", name: "改写提示词", content: "Original text", folderId: "common", tags: ["U3"])
        ].map { SearchResult(prompt: $0, rank: 0, folderPath: nil) }
        let sut = try makeSUT(searchAction: { _ in entries })
        defer { sut.cleanup() }
        sut.results = entries
        sut.refreshNotchFolders([Folder(id: "common", name: "常用指令")])
        XCTAssertEqual(sut.selectedResultId, "previous")
        sut.searchNotch("u3")
        XCTAssertNil(sut.selectedResultId)
        await waitUntil { !sut.isSearching }
        XCTAssertEqual(sut.selectedResultId, "best")
        sut.moveSelectionDown()
        sut.search()
        await waitUntil { !sut.isSearching }
        XCTAssertEqual(sut.selectedResultId, "previous")
    }

    func test_notchRanksExactCodeAndTitleAheadOfBodyWithoutReorderingTies() {
        let entries = [
            Prompt(id: "a", name: "文档", content: "U1"),
            Prompt(id: "b", name: "另一个 U1", content: "b"),
            Prompt(id: "c", name: "复述目标", content: "c", tags: ["U1", "英文"]),
            Prompt(id: "d", name: "对照", content: "U1")
        ].map { SearchResult(prompt: $0, rank: 0, folderPath: nil) }
        XCTAssertEqual(NotchMatches.prioritize(entries, for: " u1 ").map(\.id), ["c", "b", "a", "d"])
        XCTAssertEqual(NotchMatches.prioritize(entries, for: " ").map(\.id), ["a", "b", "c", "d"])
    }

    private func makeSUT(
        dismissAfterCopy: Bool = false,
        clipboard: ClipboardMock? = nil,
        history: ClipboardHistoryMock? = nil,
        pasteService: (any PasteServicing)? = nil,
        sleep: @escaping LauncherViewModel.AsyncSleep = { _ in },
        searchAction: LauncherViewModel.SearchAction? = nil,
        incrementUseCountAction: LauncherViewModel.IncrementUseCountAction? = nil
    ) throws -> LauncherViewModel {
        let settingsDefaults = try XCTUnwrap(settingsDefaults)
        settingsDefaults.set(dismissAfterCopy, forKey: "dismissAfterCopy")
        let settings = AppSettings(userDefaults: settingsDefaults)
        let clipboard = clipboard ?? ClipboardMock()
        let history = history ?? ClipboardHistoryMock()
        let pasteService = pasteService ?? PasteServiceMock()

        return LauncherViewModel(
            searchEngine: try XCTUnwrap(engine),
            promptRepo: try XCTUnwrap(repo),
            settings: settings,
            clipboard: clipboard,
            clipboardHistory: history,
            pasteService: pasteService,
            sleep: sleep,
            searchAction: searchAction,
            incrementUseCountAction: incrementUseCountAction
        )
    }

    private func waitForPrompt(id: String) async throws -> Prompt? {
        let repo = try XCTUnwrap(repo)
        for _ in 0..<1_000 {
            if let prompt = try await repo.fetch(id: id), prompt.useCount > 0 {
                return prompt
            }
            await Task.yield()
        }
        return try await repo.fetch(id: id)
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

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<1_000 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Condition was not satisfied within 1,000 scheduler yields")
    }
}
// swiftlint:enable type_body_length

@MainActor
private final class ClipboardMock: ClipboardProviding {
    private(set) var copiedText: String?

    func copy(_ text: String) {
        copiedText = text
    }

    func currentString() -> String? {
        copiedText
    }
}

@MainActor
private final class ClipboardHistoryMock: ClipboardHistoryRecording {
    private(set) var recordedIds: [String] = []

    func record(prompt: Prompt) {
        record(id: prompt.id, name: prompt.name, content: prompt.content)
    }

    func record(id: String, name: String, content: String) {
        recordedIds.append(id)
    }
}

@MainActor
private final class PasteServiceMock: PasteServicing {
    private(set) var copiedAndPastedTexts: [String] = []
    private(set) var requestedTexts: [String] = []
    var outcome: PasteOutcome = .pasteScheduled

    func copyAndPaste(
        _ text: String,
        beforePaste: @escaping () -> Void,
        completion: @escaping (PasteOutcome) -> Void
    ) {
        requestedTexts.append(text)
        copiedAndPastedTexts.append(text)
        if outcome == .pasteScheduled { beforePaste() }
        completion(outcome)
    }
}

private actor SleepGate {
    private struct PendingCountWaiter {
        let count: Int
        let expectation: XCTestExpectation
    }

    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var pendingCountWaiters: [UUID: PendingCountWaiter] = [:]
    private var permits = 0

    func sleep(_ nanoseconds: UInt64) async {
        _ = nanoseconds
        if permits > 0 {
            permits -= 1
            return
        }
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
            notifyPendingCountWaiters()
        }
    }

    func waitForPendingCount(_ count: Int) async -> Bool {
        guard continuations.count < count else { return true }
        let id = UUID()
        let expectation = XCTestExpectation(description: "SleepGate registered \(count) pending sleeps")
        pendingCountWaiters[id] = PendingCountWaiter(count: count, expectation: expectation)

        // Enqueue notifications establish readiness; the timeout only bounds a missing event.
        let result = await XCTWaiter.fulfillment(of: [expectation], timeout: 3)
        pendingCountWaiters.removeValue(forKey: id)
        return result == .completed
    }

    private func notifyPendingCountWaiters() {
        let readyIDs = pendingCountWaiters.compactMap { id, waiter in
            continuations.count >= waiter.count ? id : nil
        }
        for id in readyIDs {
            pendingCountWaiters.removeValue(forKey: id)?.expectation.fulfill()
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
