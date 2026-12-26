import Foundation
import GRDB
import OSLog

enum PromptScope: String, CaseIterable, Identifiable {
    case all, pinned, recent

    var id: Self { self }
    var title: String {
        switch self {
        case .all: L10n.text("全部", "All")
        case .pinned: L10n.text("置顶", "Pinned")
        case .recent: L10n.text("最近使用", "Recent")
        }
    }

    var symbol: String {
        switch self {
        case .all: "tray"
        case .pinned: "pin"
        case .recent: "clock"
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: L10n.text("暂无提示词", "No Prompts Yet")
        case .pinned: L10n.text("暂无置顶提示词", "No Pinned Prompts")
        case .recent: L10n.text("暂无最近使用", "No Recent Prompts")
        }
    }
}

enum LauncherActionError {
    case delete(any Error), duplicate(any Error), pin(any Error), reorder(any Error)

    var message: String {
        switch self {
        case let .delete(error):
            L10n.text("删除失败。", "Couldn’t delete the prompt.") + " " + error.localizedDescription
        case let .duplicate(error):
            L10n.text("复制条目失败。", "Couldn’t duplicate the prompt.") + " " + error.localizedDescription
        case let .pin(error):
            L10n.text("无法更改置顶。", "Couldn’t update the pin.") + " " + error.localizedDescription
        case let .reorder(error):
            L10n.text("无法调整顺序。", "Couldn’t reorder pinned prompts.") + " " + error.localizedDescription
        }
    }
}

struct PromptLookupContext {
    let query: String
    let scope: PromptScope
    let selection: SearchResult.ID?
    var folderID: String?
    var topicTag: String?
    var folderIDs: Set<String>?
}

@MainActor
final class LauncherViewModel: ObservableObject {
    typealias AsyncSleep = @Sendable (UInt64) async -> Void
    typealias SearchAction = (String) async throws -> [SearchResult]
    typealias IncrementUseCountAction = (String) async throws -> Void

    @Published private(set) var notchNavigation: NotchNavigation?
    @Published var folderFilter: Set<String>? {
        didSet { if oldValue != folderFilter { cachedLists.removeAll(keepingCapacity: true) } }
    }
    @Published var topicTag: String? {
        didSet { if oldValue != topicTag { cachedLists.removeAll(keepingCapacity: true) } }
    }
    @Published var scope = PromptScope.all
    @Published var actionError: LauncherActionError?
    @Published var libraryUnavailable = false
    var databaseWriter: any DatabaseWriter { promptRepo.databaseWriter }
    // Keep only a few views of one immutable result set. Moving the keyboard
    // selection or showing copy feedback must not decode/sort every row again.
    private struct FilterKey: Hashable {
        let scope: PromptScope
        let root: String?
        let topic: String?
    }

    private var cachedLists: [FilterKey: [SearchResult]] = [:]
    private var rankedList: [SearchResult]?
    private var positionHint = 0

    private func resetProjection() {
        rankedList = nil
        cachedLists.removeAll(keepingCapacity: true)
    }

    var lookupContext: PromptLookupContext {
        PromptLookupContext(
            query: query,
            scope: scope,
            selection: selectedResultId,
            folderID: notchNavigation?.folderID ?? selectedFolderId,
            topicTag: notchNavigation?.topicTag ?? topicTag,
            folderIDs: notchNavigation?.folderIDs ?? folderFilter
        )
    }

    func applyLookupContext(_ context: PromptLookupContext) {
        notchNavigation = nil
        resetProjection()
        folderFilter = context.folderIDs ?? context.folderID.map { [$0] }
        selectedFolderId = context.folderID
        topicTag = context.topicTag
        scope = context.scope
        query = context.query
        selectedResultId = context.selection
    }

    @Published var selectedFolderId: String?

    @Published private(set) var isSearching = false
    @Published var query = "" { didSet { if oldValue != query { resetProjection() } } }
    @Published var results: [SearchResult] = [] { didSet { resetProjection() } }
    @Published var selectedResultId: SearchResult.ID?
    @Published var showCopyConfirmation = false
    @Published private(set) var presentationGeneration = 0
    @Published private(set) var searchError: UserFacingError?
    @Published private(set) var pasteFallbackError: UserFacingError?

    var selectedIndex: Int { position(in: visibleResults) ?? 0 }

    private func position(in matches: [SearchResult]) -> Int? {
        guard let selectedResultId else { return nil }
        if matches.indices.contains(positionHint), matches[positionHint].id == selectedResultId {
            return positionHint
        }
        guard let index = matches.firstIndex(where: { $0.id == selectedResultId }) else { return nil }
        positionHint = index
        return index
    }

    private let searchEngine: SearchEngine
    private let promptRepo: PromptRepository
    private let settings: AppSettings
    private let clipboard: any ClipboardProviding
    private let clipboardHistory: any ClipboardHistoryRecording
    private let pasteService: any PasteServicing
    private let sleep: AsyncSleep
    private let searchAction: SearchAction
    private let incrementUseCountAction: IncrementUseCountAction
    private let logger = Logger(subsystem: "Promptly", category: "LauncherViewModel")
    private var searchTask: Task<Void, Never>?
    private var searchGeneration = 0
    private var copyFeedbackTask: Task<Void, Never>?
    private var copyFeedbackGeneration = 0

    var onDismiss: (() -> Void)?
    // A shelf can retain its rows for the short closing transition.
    var onCopyDismiss: (() -> Void)?
    var onEditPrompt: ((Prompt) -> Void)?

    init(
        searchEngine: SearchEngine? = nil,
        promptRepo: PromptRepository? = nil,
        settings: AppSettings? = nil,
        clipboard: (any ClipboardProviding)? = nil,
        clipboardHistory: (any ClipboardHistoryRecording)? = nil,
        pasteService: (any PasteServicing)? = nil,
        sleep: @escaping AsyncSleep = { nanoseconds in
            try? await Task.sleep(nanoseconds: nanoseconds)
        },
        searchAction: SearchAction? = nil,
        incrementUseCountAction: IncrementUseCountAction? = nil
    ) {
        let resolvedSearchEngine = searchEngine ?? SearchEngine()
        let resolvedPromptRepo = promptRepo ?? PromptRepository()
        self.searchEngine = resolvedSearchEngine
        self.promptRepo = resolvedPromptRepo
        self.settings = settings ?? AppSettings()
        self.clipboard = clipboard ?? ClipboardManager.shared
        self.clipboardHistory = clipboardHistory ?? ClipboardHistory.shared
        self.pasteService = pasteService ?? PasteService.shared
        self.sleep = sleep
        self.searchAction = searchAction ?? { query in
            try await resolvedSearchEngine.search(query: query, limit: Int.max)
        }
        self.incrementUseCountAction = incrementUseCountAction ?? { id in
            try await resolvedPromptRepo.incrementUseCount(id: id)
        }
    }

    func moveSelectionUp() { moveSelection(by: -1) }
    func moveSelectionDown() { moveSelection(by: 1) }

    private func moveSelection(by delta: Int) {
        let matches = visibleResults
        let next = (position(in: matches) ?? 0) + delta
        guard matches.indices.contains(next) else { return }
        positionHint = next
        selectedResultId = matches[next].id
    }

    func copySelected() {
        guard !isSearching, searchError == nil, let result = selectedResult else { return }
        clipboard.copy(result.prompt.content)
        clipboardHistory.record(prompt: result.prompt)
        Task {
            do {
                try await incrementUseCountAction(result.prompt.id)
            } catch {
                logger.error("Use-count update failed after copy: \(error.localizedDescription)")
            }
        }
        cancelCopyFeedback()
        showCopyConfirmation = true
        let generation = copyFeedbackGeneration
        let shouldDismiss = settings.dismissAfterCopy
        copyFeedbackTask = Task { @MainActor [weak self, sleep] in
            await sleep(shouldDismiss ? 800_000_000 : 2_000_000_000)
            guard !Task.isCancelled, let self, self.copyFeedbackGeneration == generation else { return }
            self.copyFeedbackTask = nil
            if shouldDismiss {
                if let close = self.onCopyDismiss { close() } else { self.dismiss() }
            } else {
                self.showCopyConfirmation = false
            }
        }
    }

    func copyAndPasteSelected() {
        guard !isSearching, searchError == nil, let result = selectedResult else { return }
        cancelCopyFeedback()
        clipboardHistory.record(prompt: result.prompt)
        Task {
            do {
                try await incrementUseCountAction(result.prompt.id)
            } catch {
                logger.error("Use-count update failed after copy and paste: \(error.localizedDescription)")
            }
        }
        pasteService.copyAndPaste(
            result.prompt.content,
            beforePaste: { [weak self] in self?.dismiss() },
            completion: { [weak self] outcome in
                guard outcome == .copiedOnly else { return }
                self?.pasteFallbackError = .failed(.pasteWithoutAccessibility, allowsRetry: false)
            }
        )
    }

    func dismissPasteFallback() {
        pasteFallbackError = nil
    }

    func editSelected() {
        guard !isSearching, searchError == nil, let result = selectedResult else { return }
        onEditPrompt?(result.prompt)
        dismiss()
    }

    func dismiss() {
        isSearching = false
        cancelCopyFeedback()
        searchGeneration += 1
        searchTask?.cancel()
        searchTask = nil
        query = ""
        results = []
        selectedResultId = nil
        searchError = nil
        pasteFallbackError = nil
        if notchNavigation != nil {
            notchNavigation = nil
            scope = .all
        }
        onDismiss?()
    }

    func filterChanged() {
        if !isSearching, selectedResult == nil { selectedResultId = visibleResults.first?.id }
    }

    func deletePrompt(_ prompt: Prompt) {
        Task {
            do {
                try await promptRepo.delete(ids: [prompt.id])
                refreshResults()
            } catch {
                actionError = .delete(error)
            }
        }
    }

    func duplicatePrompt(_ prompt: Prompt) {
        Task {
            do {
                _ = try await promptRepo.duplicate(prompt)
                refreshResults()
            } catch {
                actionError = .duplicate(error)
            }
        }
    }

    func togglePin(_ prompt: Prompt) {
        Task {
            do {
                try await promptRepo.toggleFavorite(id: prompt.id)
                refreshResults()
            } catch {
                actionError = .pin(error)
            }
        }
    }

    func movePin(_ prompt: Prompt, direction: Int) {
        Task {
            do {
                try await promptRepo.movePinned(id: prompt.id, direction: direction)
                refreshResults()
            } catch {
                actionError = .reorder(error)
            }
        }
    }

    /// A newly shown native panel may reuse the same SwiftUI view and view model.
    func presentationDidOpen() {
        cancelCopyFeedback()
        presentationGeneration += 1
    }

    func loadInitialResults() { refreshResults() }

    func retrySearch() {
        searchError = nil
        refreshResults()
    }

    func cleanup() {
        resetProjection()
        isSearching = false
        cancelCopyFeedback()
        searchGeneration += 1
        searchTask?.cancel()
        searchTask = nil
        onDismiss = nil
        onCopyDismiss = nil
        onEditPrompt = nil
    }

    private func cancelCopyFeedback() {
        copyFeedbackGeneration += 1
        copyFeedbackTask?.cancel()
        copyFeedbackTask = nil
        showCopyConfirmation = false
    }

    var selectedResult: SearchResult? {
        let matches = visibleResults
        guard let index = position(in: matches) else { return nil }
        return matches[index]
    }
}

extension LauncherViewModel {
    func refreshNotchFolders(_ folders: [Folder]) {
        cachedLists.removeAll(keepingCapacity: true)
        if var navigation = notchNavigation {
            navigation.refresh(folders: folders)
            notchNavigation = navigation
        } else {
            notchNavigation = NotchNavigation(folders: folders)
        }
        filterChanged()
    }

    func searchNotch(_ text: String) {
        guard query != text else { return }
        cancelCopyFeedback()
        selectedResultId = nil
        query = text
        search()
    }

    func selectNotchRoot(_ id: String?) {
        notchNavigation?.selectRoot(id)
        selectNotchScope(.all)
    }

    func selectNotchTopic(_ id: String?) {
        notchNavigation?.selectTopic(id)
        selectNotchScope(.all)
    }

    func selectNotchScope(_ next: PromptScope) {
        cancelCopyFeedback()
        scope = next
        selectedResultId = isSearching ? nil : visibleResults.first?.id
    }

    func copyNotchResult(at index: Int) {
        guard !isSearching, notchNavigation != nil else { return }
        let matches = visibleResults
        guard matches.indices.contains(index) else { return }
        selectedResultId = matches[index].id
        copySelected()
    }
}

extension LauncherViewModel {
    var visibleResults: [SearchResult] {
        guard searchError == nil, !libraryUnavailable else { return [] }
        let navigation = notchNavigation
        let key = FilterKey(scope: scope, root: navigation?.rootID, topic: navigation?.topicID)
        if let existing = cachedLists[key] { return existing }

        let prioritized = navigation != nil && scope != .recent && !query.isEmpty && !isSearching
        if prioritized && rankedList == nil {
            rankedList = NotchMatches.prioritize(results, for: query)
        }
        let source = prioritized ? rankedList ?? results : results
        let folders = folderFilter
        let tag = topicTag
        if scope == .all, folders == nil, navigation?.rootID == nil, tag == nil { return source }
        let context = scope
        var matching = source.filter { result in
            if context == .pinned && !result.prompt.isFavorite { return false }
            if context == .recent && result.prompt.lastUsedAt == nil { return false }
            if let navigation, !navigation.includes(result.prompt) { return false }
            if let folders {
                guard let folder = result.prompt.folderId, folders.contains(folder) else { return false }
            }
            if let tag, !result.prompt.tags.contains(tag) { return false }
            return true
        }
        if context == .recent {
            matching.sort { lhs, rhs in
                let left = lhs.prompt.lastUsedAt ?? .distantPast
                let right = rhs.prompt.lastUsedAt ?? .distantPast
                return left == right ? lhs.id < rhs.id : left > right
            }
        }
        if !isSearching {
            if cachedLists.count >= 4 { cachedLists.removeAll(keepingCapacity: true) }
            cachedLists[key] = matching
        }
        return matching
    }
}

extension LauncherViewModel {
    func search() { startSearch(debounce: !query.isEmpty) }

    func searchLauncher(_ text: String) {
        guard query != text else { return }
        cancelCopyFeedback()
        query = text
        search()
    }

    func refreshResults() { startSearch(debounce: false) }

    private func startSearch(debounce: Bool) {
        isSearching = true
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        let querySnapshot = query
        searchTask = Task {
            if debounce { await sleep(50_000_000) }
            guard !Task.isCancelled else { return }

            do {
                let newResults = try await searchAction(querySnapshot)
                guard !Task.isCancelled else { return }
                let ranked = notchNavigation != nil && !querySnapshot.isEmpty
                    ? await NotchMatches.prepare(newResults, for: querySnapshot) : nil
                guard generation == searchGeneration,
                      !Task.isCancelled,
                      querySnapshot == self.query else { return }
                results = newResults
                rankedList = ranked
                isSearching = false
                searchError = nil
                let matches = visibleResults
                if position(in: matches) == nil {
                    positionHint = 0
                    selectedResultId = matches.first?.id
                }
            } catch {
                guard generation == searchGeneration,
                      !Task.isCancelled,
                      !(error is CancellationError),
                      querySnapshot == self.query else { return }
                logger.error("Search failed: \(error.localizedDescription)")
                isSearching = false
                searchError = .failed(.search)
            }
        }
    }
}
