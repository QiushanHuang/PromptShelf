import Foundation
import GRDB
import OSLog

@MainActor
final class PromptViewModel: ObservableObject {
    typealias DeletePromptsAction = ([String]) async throws -> Void
    typealias DeleteFolderAction = (Folder) async throws -> Void
    typealias FolderImpactAction = (String) async throws -> FolderDeletionImpact
    typealias ObservationProvider = (String?) -> AsyncThrowingStream<[Prompt], Error>
    typealias DuplicateAction = (Prompt) async throws -> Void
    @Published var prompts: [Prompt] = []
    @Published var selectedPromptIds: Set<String> = []
    @Published var sortOrder: SortOrder = .updatedAt
    @Published private(set) var userFacingError: UserFacingError?
    @Published private(set) var observationError: UserFacingError?
    @Published private(set) var pendingDeletion: PendingDeletion?
    @Published private(set) var pendingFolderPreparation: FolderDeletionPreparation?
    @Published private(set) var isConfirmingDeletion = false

    enum SortOrder: String, CaseIterable {
        case name, updatedAt, useCount, createdAt

        var title: String {
            switch self {
            case .name: L10n.text("名称", "Name")
            case .updatedAt: L10n.text("修改时间", "Date Modified")
            case .useCount: L10n.text("使用次数", "Most Used")
            case .createdAt: L10n.text("创建时间", "Date Created")
            }
        }
    }

    private let promptRepo: PromptRepository
    private let observer: DatabaseObserver
    private let dbWriter: any DatabaseWriter
    private let deletePromptsAction: DeletePromptsAction
    private let deleteFolderAction: DeleteFolderAction
    private let folderImpactAction: FolderImpactAction
    private let observationProvider: ObservationProvider
    private let duplicateAction: DuplicateAction
    private let logger = Logger(subsystem: "Promptly", category: "PromptViewModel")
    private var observationTask: Task<Void, Never>?
    private var observedFolderId: String?
    private var folderPreparationGeneration = 0
    private var observationGeneration = 0
    private var actionGeneration = 0

    init(
        promptRepo: PromptRepository? = nil,
        observer: DatabaseObserver? = nil,
        dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter,
        deletePromptsAction: DeletePromptsAction? = nil,
        deleteFolderAction: DeleteFolderAction? = nil,
        folderImpactAction: FolderImpactAction? = nil,
        observationProvider: ObservationProvider? = nil,
        duplicateAction: DuplicateAction? = nil
    ) {
        let resolvedPromptRepo = promptRepo ?? PromptRepository()
        let resolvedObserver = observer ?? DatabaseObserver()
        self.promptRepo = resolvedPromptRepo
        self.observer = resolvedObserver
        self.dbWriter = dbWriter
        self.deletePromptsAction = deletePromptsAction ?? { ids in
            try await resolvedPromptRepo.delete(ids: ids)
        }
        self.deleteFolderAction = deleteFolderAction ?? { folder in
            try await FolderRepository(dbWriter: dbWriter).delete(folder)
        }
        self.folderImpactAction = folderImpactAction ?? { folderId in
            try await Self.computeFolderDeletionImpact(folderId: folderId, dbWriter: dbWriter)
        }
        self.observationProvider = observationProvider ?? { folderId in
            AsyncThrowingStream { continuation in
                let task = Task {
                    do {
                        let observation = folderId.map(resolvedObserver.observePrompts(inFolder:))
                            ?? resolvedObserver.observeAllPrompts()
                        for try await prompts in observation.values(in: dbWriter) {
                            continuation.yield(prompts)
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
        self.duplicateAction = duplicateAction ?? { prompt in
            _ = try await resolvedPromptRepo.duplicate(prompt)
        }
    }

    func startObserving(folderId: String? = nil) {
        observedFolderId = folderId
        observationGeneration += 1
        let generation = observationGeneration
        observationTask?.cancel()
        observationTask = Task {
            do {
                for try await prompts in observationProvider(folderId) {
                    guard generation == observationGeneration, !Task.isCancelled else { return }
                    self.prompts = self.sorted(prompts)
                    self.observationError = nil
                }
            } catch {
                guard generation == observationGeneration,
                      !Task.isCancelled,
                      !(error is CancellationError) else { return }
                logger.error("Observation failed: \(error.localizedDescription)")
                observationError = .failed(.observePrompts)
            }
        }
    }

    func stopObserving() {
        observationGeneration += 1
        observationTask?.cancel()
        observationTask = nil
    }

    func retryObservation() {
        observationError = nil
        startObserving(folderId: observedFolderId)
    }

    func deleteSelected() async {
        let targets = prompts
            .filter { selectedPromptIds.contains($0.id) }
            .map { PromptDeletionTarget(id: $0.id, name: $0.name) }
        guard !targets.isEmpty else { return }
        beginDeletionIntent()
        if let target = targets.first, targets.count == 1 {
            pendingDeletion = .prompt(id: target.id, name: target.name)
        } else {
            pendingDeletion = .prompts(targets: targets)
        }
    }

    func deletePrompt(_ prompt: Prompt) async {
        beginDeletionIntent()
        pendingDeletion = .prompt(id: prompt.id, name: prompt.name)
    }

    func prepareFolderDeletion(_ folder: Folder) async {
        beginDeletionIntent()
        let generation = folderPreparationGeneration
        pendingFolderPreparation = FolderDeletionPreparation(id: folder.id, name: folder.name)
        do {
            let impact = try await folderImpactAction(folder.id)
            guard generation == folderPreparationGeneration else { return }
            pendingDeletion = .folder(
                id: folder.id,
                name: folder.name,
                descendantFolderCount: impact.descendantFolderCount,
                affectedPromptCount: impact.affectedPromptCount
            )
            userFacingError = nil
            pendingFolderPreparation = nil
        } catch {
            guard generation == folderPreparationGeneration else { return }
            logger.error("Folder deletion impact failed: \(error.localizedDescription)")
            userFacingError = .failed(.deleteFolder)
        }
    }

    func cancelDeletion() {
        guard !isConfirmingDeletion else { return }
        folderPreparationGeneration += 1
        pendingDeletion = nil
        pendingFolderPreparation = nil
        userFacingError = nil
    }

    func confirmDeletion() async {
        guard let pendingDeletion, !isConfirmingDeletion else { return }
        let intentGeneration = folderPreparationGeneration
        isConfirmingDeletion = true
        defer { isConfirmingDeletion = false }

        do {
            switch pendingDeletion {
            case let .prompt(id, _):
                let ids = [id]
                try await deletePromptsAction(ids)
                guard intentGeneration == folderPreparationGeneration else { return }
                selectedPromptIds.subtract(ids)
            case let .prompts(targets):
                let ids = targets.map(\.id)
                try await deletePromptsAction(ids)
                guard intentGeneration == folderPreparationGeneration else { return }
                selectedPromptIds.subtract(ids)
            case let .folder(id, _, _, _):
                guard let folder = try await FolderRepository(dbWriter: dbWriter).fetch(id: id) else {
                    throw PromptRepositoryError.notFound(id: id)
                }
                try await deleteFolderAction(folder)
            }
            guard intentGeneration == folderPreparationGeneration else { return }
            self.pendingDeletion = nil
            userFacingError = nil
        } catch {
            guard intentGeneration == folderPreparationGeneration else { return }
            logger.error("Deletion failed: \(error.localizedDescription)")
            let operation: UserFacingError.Operation
            if case .folder = pendingDeletion { operation = .deleteFolder } else { operation = .deletePrompt }
            userFacingError = .failed(operation)
        }
    }

    func retryDeletion() async {
        userFacingError = nil
        if let preparation = pendingFolderPreparation {
            await prepareFolderDeletion(
                Folder(id: preparation.id, name: preparation.name)
            )
            return
        }
        await confirmDeletion()
    }

    func duplicatePrompt(_ prompt: Prompt) async {
        let generation = beginAction()
        do {
            try await duplicateAction(prompt)
            clearActionError(ifCurrent: generation)
        } catch {
            guard generation == actionGeneration else { return }
            logger.error("Duplicate failed: \(error.localizedDescription)")
            userFacingError = .failed(.duplicatePrompt)
        }
    }

    func toggleFavorite(_ prompt: Prompt) async {
        let generation = beginAction()
        do {
            try await promptRepo.toggleFavorite(id: prompt.id)
            clearActionError(ifCurrent: generation)
        } catch {
            guard generation == actionGeneration else { return }
            logger.error("Toggle favorite failed: \(error.localizedDescription)")
            userFacingError = .failed(.toggleFavorite)
        }
    }

    func movePrompts(_ ids: [String], toFolder folderId: String?) async {
        let generation = beginAction()
        do {
            try await promptRepo.move(promptIds: ids, toFolder: folderId)
            clearActionError(ifCurrent: generation)
        } catch {
            guard generation == actionGeneration else { return }
            logger.error("Move failed: \(error.localizedDescription)")
            userFacingError = .failed(.movePrompt)
        }
    }

    func applySortOrder(_ order: SortOrder) {
        sortOrder = order
        prompts = sorted(prompts)
    }

    private func sorted(_ prompts: [Prompt]) -> [Prompt] {
        switch sortOrder {
        case .name:
            return prompts.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .updatedAt:
            return prompts.sorted { $0.updatedAt > $1.updatedAt }
        case .useCount:
            return prompts.sorted { $0.useCount > $1.useCount }
        case .createdAt:
            return prompts.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private static func computeFolderDeletionImpact(
        folderId: String,
        dbWriter: any DatabaseWriter
    ) async throws -> FolderDeletionImpact {
        try await dbWriter.read { db in
            let folders = try Folder.fetchAll(db)
            let childrenByParent = Dictionary(grouping: folders, by: \.parentId)
            var affectedIds: Set<String> = [folderId]
            var queue = [folderId]
            while let current = queue.popLast() {
                for child in childrenByParent[current] ?? [] where affectedIds.insert(child.id).inserted {
                    queue.append(child.id)
                }
            }
            let promptCount = try Prompt
                .filter(affectedIds.contains(Prompt.Columns.folderId))
                .fetchCount(db)
            return FolderDeletionImpact(
                descendantFolderCount: affectedIds.count - 1,
                affectedPromptCount: promptCount
            )
        }
    }

    private func beginDeletionIntent() {
        folderPreparationGeneration += 1
        actionGeneration += 1
        pendingDeletion = nil
        pendingFolderPreparation = nil
        userFacingError = nil
    }

    func dismissUserFacingError() {
        actionGeneration += 1
        userFacingError = nil
    }

    private func beginAction() -> Int {
        actionGeneration += 1
        return actionGeneration
    }

    private func clearActionError(ifCurrent generation: Int) {
        guard generation == actionGeneration else { return }
        userFacingError = nil
    }
}

extension PromptViewModel {
    /// Executes the immutable confirmation the user approved, even if presentation dismissal
    /// cleared the live alert binding before SwiftUI delivered the button action.
    func confirmDeletion(_ approvedDeletion: PendingDeletion) async {
        beginDeletionIntent()
        pendingDeletion = approvedDeletion
        await confirmDeletion()
    }

    func retryDeletion(
        approvedDeletion: PendingDeletion?,
        preparation: FolderDeletionPreparation?
    ) async {
        if let preparation {
            await prepareFolderDeletion(Folder(id: preparation.id, name: preparation.name))
        } else if let approvedDeletion {
            await confirmDeletion(approvedDeletion)
        }
    }
}
