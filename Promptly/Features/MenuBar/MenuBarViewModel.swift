import Foundation
import GRDB
import OSLog

@MainActor
final class MenuBarDeletionController: ObservableObject {
    typealias DeleteAction = ([String]) async throws -> Void

    @Published private(set) var pendingDeletion: PendingDeletion?
    @Published private(set) var error: UserFacingError?
    @Published private(set) var isDeleting = false

    private let deleteAction: DeleteAction
    private let logger = Logger(subsystem: "Promptly", category: "MenuBarDeletion")

    init(deleteAction: @escaping DeleteAction) {
        self.deleteAction = deleteAction
    }

    func begin(_ deletion: PendingDeletion) {
        guard !isDeleting else { return }
        pendingDeletion = deletion
        error = nil
    }

    func dismiss() {
        guard !isDeleting else { return }
        pendingDeletion = nil
        error = nil
    }

    func confirm(_ approvedDeletion: PendingDeletion) async {
        guard case let .prompt(id, _) = approvedDeletion, !isDeleting else { return }
        pendingDeletion = approvedDeletion
        error = nil
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await deleteAction([id])
            pendingDeletion = nil
        } catch {
            logger.error("Delete failed: \(error.localizedDescription)")
            pendingDeletion = approvedDeletion
            self.error = .failed(.deletePrompt)
        }
    }
}

struct MenuBarSnapshot {
    var folders: [Folder] = []
    var recentPrompts: [Prompt] = []
    var favoritePrompts: [Prompt] = []
    var folderPromptCounts: [String: Int] = [:]
}

enum MenuBarSearchState: Equatable {
    case idle
    case pending(query: String)
    case completed(query: String, resultIDs: [String])
    case failed(query: String)
}

@MainActor
final class MenuBarViewModel: ObservableObject {
    typealias AsyncSleep = @Sendable (UInt64) async -> Void
    typealias SearchAction = (String) async throws -> [SearchResult]
    typealias ObservationProvider = () -> AsyncThrowingStream<MenuBarSnapshot, Error>
    typealias PromptIDAction = (String) async throws -> Void
    typealias PromptAction = (Prompt) async throws -> Void
    typealias MoveAction = ([String], String?) async throws -> Void

    @Published var folders: [Folder] = []
    @Published var recentPrompts: [Prompt] = []
    @Published var favoritePrompts: [Prompt] = []
    @Published var selectedFolder: Folder?
    @Published var searchQuery = ""
    @Published var searchResults: [SearchResult] = []
    @Published var folderPromptCounts: [String: Int] = [:]
    @Published private(set) var searchState: MenuBarSearchState = .idle
    @Published private(set) var searchError: UserFacingError?
    @Published private(set) var observationError: UserFacingError?
    @Published private(set) var userFacingError: UserFacingError?

    private let sleep: AsyncSleep
    private let searchAction: SearchAction
    private let observationProvider: ObservationProvider
    private let toggleFavoriteAction: PromptIDAction
    private let duplicateAction: PromptAction
    private let moveAction: MoveAction
    private let logger = Logger(subsystem: "Promptly", category: "MenuBarViewModel")
    private var observationTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var observationGeneration = 0
    private var searchGeneration = 0
    private var actionGeneration = 0

    init(
        observer: DatabaseObserver = DatabaseObserver(),
        searchEngine: SearchEngine = SearchEngine(),
        dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter,
        sleep: @escaping AsyncSleep = { nanoseconds in try? await Task.sleep(nanoseconds: nanoseconds) },
        searchAction: SearchAction? = nil,
        observationProvider: ObservationProvider? = nil,
        toggleFavoriteAction: PromptIDAction? = nil,
        duplicateAction: PromptAction? = nil,
        moveAction: MoveAction? = nil
    ) {
        _ = observer
        let promptRepo = PromptRepository(dbWriter: dbWriter)
        self.sleep = sleep
        self.searchAction = searchAction ?? { query in try await searchEngine.search(query: query) }
        self.observationProvider = observationProvider ?? {
            Self.makeObservationStream(dbWriter: dbWriter)
        }
        self.toggleFavoriteAction = toggleFavoriteAction ?? { id in
            try await promptRepo.toggleFavorite(id: id)
        }
        self.duplicateAction = duplicateAction ?? { prompt in _ = try await promptRepo.duplicate(prompt) }
        self.moveAction = moveAction ?? { ids, folderId in
            try await promptRepo.move(promptIds: ids, toFolder: folderId)
        }
    }

    func startObserving() {
        observationGeneration += 1
        let generation = observationGeneration
        observationTask?.cancel()
        observationTask = Task {
            do {
                for try await snapshot in observationProvider() {
                    guard generation == observationGeneration, !Task.isCancelled else { return }
                    folders = snapshot.folders
                    recentPrompts = snapshot.recentPrompts
                    favoritePrompts = snapshot.favoritePrompts
                    folderPromptCounts = snapshot.folderPromptCounts
                    observationError = nil
                }
            } catch {
                guard generation == observationGeneration,
                      !Task.isCancelled,
                      !(error is CancellationError) else { return }
                logger.error("Menu observation failed: \(error.localizedDescription)")
                observationError = .failed(.observePrompts)
            }
        }
    }

    func retryObservation() {
        observationError = nil
        startObserving()
    }

    func stopObserving() {
        observationGeneration += 1
        observationTask?.cancel()
        observationTask = nil
        searchGeneration += 1
        searchTask?.cancel()
        searchTask = nil
    }

    func search() {
        searchGeneration += 1
        let generation = searchGeneration
        let query = searchQuery
        searchTask?.cancel()
        searchState = .pending(query: query)
        searchTask = Task {
            await sleep(50_000_000)
            guard generation == searchGeneration, !Task.isCancelled else { return }
            do {
                let results = try await searchAction(query)
                guard generation == searchGeneration,
                      !Task.isCancelled,
                      query == searchQuery else { return }
                searchResults = results
                searchError = nil
                searchState = .completed(query: query, resultIDs: results.map(\.id))
            } catch {
                guard generation == searchGeneration,
                      !Task.isCancelled,
                      !(error is CancellationError),
                      query == searchQuery else { return }
                logger.error("Search failed: \(error.localizedDescription)")
                searchError = .failed(.search)
                searchState = .failed(query: query)
            }
        }
    }

    func retrySearch() {
        searchError = nil
        search()
    }

    #if UI_TEST_HOST
    var uiTestSearchStatus: String {
        switch searchState {
        case .idle:
            return "idle"
        case let .pending(query):
            return "pending:\(query)"
        case let .completed(query, resultIDs):
            return "completed:\(query):\(resultIDs.joined(separator: ","))"
        case let .failed(query):
            return "failed:\(query)"
        }
    }
    #endif

    func toggleFavorite(_ prompt: Prompt) async {
        await perform(.toggleFavorite) { try await toggleFavoriteAction(prompt.id) }
    }

    func duplicate(_ prompt: Prompt) async {
        await perform(.duplicatePrompt) { try await duplicateAction(prompt) }
    }

    func move(promptIds: [String], to folderId: String) async {
        await perform(.movePrompt) { try await moveAction(promptIds, folderId) }
    }

    func dismissUserFacingError() {
        userFacingError = nil
    }

    private func perform(_ operation: UserFacingError.Operation, action: () async throws -> Void) async {
        actionGeneration += 1
        let generation = actionGeneration
        do {
            try await action()
            guard generation == actionGeneration else { return }
            userFacingError = nil
        } catch {
            guard generation == actionGeneration else { return }
            logger.error("\(operation.rawValue) failed: \(error.localizedDescription)")
            userFacingError = .failed(operation)
        }
    }

    private static func makeObservationStream(
        dbWriter: any DatabaseWriter
    ) -> AsyncThrowingStream<MenuBarSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let observation = ValueObservation.tracking { db in
                        let folders = try Folder
                            .order(Folder.Columns.sortOrder.asc, Folder.Columns.name.asc)
                            .fetchAll(db)
                        let recent = try Prompt.order(Prompt.Columns.lastUsedAt.desc).limit(5).fetchAll(db)
                        let favorites = try Prompt
                            .filter(Prompt.Columns.isFavorite == true)
                            .order(sql: Prompt.pinOrderingSQL)
                            .fetchAll(db)
                        let rows = try Row.fetchAll(
                            db,
                            sql: "SELECT folderId, COUNT(*) AS count FROM prompts "
                                + "WHERE folderId IS NOT NULL GROUP BY folderId"
                        )
                        let counts = rows.reduce(into: [String: Int]()) { result, row in
                            if let id: String = row["folderId"] {
                                let count: Int64 = row["count"]
                                result[id] = Int(count)
                            }
                        }
                        return MenuBarSnapshot(
                            folders: folders,
                            recentPrompts: recent,
                            favoritePrompts: favorites,
                            folderPromptCounts: counts
                        )
                    }
                    for try await snapshot in observation.values(in: dbWriter) {
                        continuation.yield(snapshot)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
