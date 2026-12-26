import AppKit
import OSLog
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var viewModel: MenuBarViewModel
    @StateObject private var clipboardHistory = ClipboardHistory.shared
    @ObservedObject private var deletionController: MenuBarDeletionController
    @State private var copiedPromptId: String?

    private var launcherShortcut: String {
        #if UI_TEST_HOST
        return "⇧⌘P"
        #else
        return ShortcutDisplayProvider().currentLabel
        #endif
    }

    private let logger = Logger(subsystem: "Promptly", category: "MenuBarView")

    init(viewModel: MenuBarViewModel, deletionController: MenuBarDeletionController) {
        _viewModel = ObservedObject(wrappedValue: viewModel)
        _deletionController = ObservedObject(wrappedValue: deletionController)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchBar
            Divider()
            scrollableContent
            Divider()
            footer
        }
        .frame(width: 300, height: 440)
        .onAppear { viewModel.startObserving() }
        .onDisappear { viewModel.stopObserving() }
        .alert(item: deletionAlertBinding) { item in
            switch item {
            case let .confirmation(deletion):
                Alert(
                    title: Text(deletion.title),
                    message: Text(deletion.message),
                    primaryButton: .destructive(Text(L10n.text("删除", "Delete"))) {
                        confirmPromptDeletion(deletion)
                    },
                    secondaryButton: .cancel(Text(L10n.text("取消", "Cancel"))) { cancelPromptDeletion() }
                )
            case let .failure(error, deletion):
                Alert(
                    title: Text(error.title),
                    message: Text(error.message),
                    primaryButton: deletion != nil
                        ? .default(Text(L10n.text("重试", "Retry"))) {
                            if let deletion { confirmPromptDeletion(deletion) }
                        }
                        : .default(Text(L10n.text("好", "OK"))) { viewModel.dismissUserFacingError() },
                    secondaryButton: .cancel(Text(L10n.text("取消", "Cancel"))) {
                        if deletion != nil { cancelPromptDeletion() } else { viewModel.dismissUserFacingError() }
                    }
                )
            }
        }
    }

    // MARK: - Subviews

    private var header: some View {
        HStack {
            Text(verbatim: "PromptShelf")
                .font(.headline)
            Spacer()
            Button {
                appState.launcher.show()
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("打开快捷面板", "Open Quick Panel"))
            .help(L10n.text("打开快捷面板（\(launcherShortcut)）", "Open Quick Panel (\(launcherShortcut))"))
        }
        .padding(12)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.callout)

            TextField(L10n.text("搜索…", "Search…"), text: $viewModel.searchQuery)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("menu.searchField")
                .onChange(of: viewModel.searchQuery) {
                    viewModel.search()
                }

            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.searchQuery = ""
                    viewModel.search()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("清除搜索", "Clear Search"))
                .help(L10n.text("清除搜索", "Clear Search"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private var scrollableContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                #if UI_TEST_HOST
                UITestMenuBarDiagnostics(
                    isFixtureReady: UITestHostContext.shared.configuration?.seed == .standard,
                    searchStatus: viewModel.uiTestSearchStatus
                )
                #endif
                if let error = viewModel.observationError,
                   viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    retryState(error, action: viewModel.retryObservation)
                }
                if viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if !clipboardHistory.items.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            MenuBarSectionHeader(
                                title: L10n.text("剪贴板历史", "Clipboard History"),
                                systemImage: "doc.on.clipboard"
                            )

                            ForEach(clipboardHistory.items) { item in
                                MenuBarHistoryRow(
                                    id: item.id,
                                    name: item.name,
                                    content: item.content,
                                    isCopied: copiedPromptId == item.id,
                                    onCopy: {
                                        appState.clipboard.copy(item.content)
                                        copiedPromptId = item.id
                                        scheduleCopyConfirmationReset(for: item.id)
                                    }
                                )
                            }
                        }
                    }

                    if !viewModel.favoritePrompts.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            MenuBarSectionHeader(title: L10n.text("置顶", "Pinned"), systemImage: "pin.fill")

                            ForEach(viewModel.favoritePrompts) { prompt in
                                MenuBarPromptRow(
                                    prompt: prompt,
                                    isCopied: copiedPromptId == prompt.id,
                                    query: nil,
                                    onCopy: { copyPrompt(prompt) },
                                    menuContent: { promptContextMenu(prompt) }
                                )
                            }
                        }
                    }

                    if !viewModel.recentPrompts.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            MenuBarSectionHeader(title: L10n.text("最近使用", "Recent"), systemImage: "clock")

                            ForEach(viewModel.recentPrompts) { prompt in
                                MenuBarPromptRow(
                                    prompt: prompt,
                                    isCopied: copiedPromptId == prompt.id,
                                    query: nil,
                                    onCopy: { copyPrompt(prompt) },
                                    menuContent: { promptContextMenu(prompt) }
                                )
                            }
                        }
                    }

                    if !viewModel.folders.isEmpty {
                        folderSection
                    }

                    if viewModel.favoritePrompts.isEmpty
                        && viewModel.recentPrompts.isEmpty
                        && viewModel.folders.isEmpty
                        && viewModel.observationError == nil {
                        emptyState
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        MenuBarSectionHeader(title: L10n.text("搜索结果", "Results"), systemImage: "magnifyingglass")

                        if let error = viewModel.searchError {
                            retryState(error, action: viewModel.retrySearch)
                        }

                        if case .pending = viewModel.searchState {
                            ProgressView()
                                .accessibilityLabel(L10n.text("正在搜索", "Searching"))
                                .controlSize(.small)
                                .padding(.vertical, 4)
                        } else if viewModel.searchResults.isEmpty, viewModel.searchError == nil {
                            Text(L10n.text("没有匹配项", "No Matches"))
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 4)
                        } else if !viewModel.searchResults.isEmpty {
                            ForEach(viewModel.searchResults) { result in
                                MenuBarPromptRow(
                                    prompt: result.prompt,
                                    isCopied: copiedPromptId == result.prompt.id,
                                    query: viewModel.searchQuery,
                                    onCopy: { copyPrompt(result.prompt) },
                                    menuContent: { promptContextMenu(result.prompt) }
                                )
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func promptContextMenu(_ prompt: Prompt) -> some View {
        Button(L10n.text("复制", "Copy")) {
            copyPrompt(prompt)
        }
        Button(L10n.text("编辑", "Edit")) {
            openWindow(value: PromptEditorRoute.edit(promptId: prompt.id))
        }
        Button(prompt.isFavorite ? L10n.text("取消置顶", "Unpin") : L10n.text("置顶", "Pin")) {
            Task { await viewModel.toggleFavorite(prompt) }
        }
        Button(L10n.text("创建副本", "Duplicate")) {
            Task { await viewModel.duplicate(prompt) }
        }
        Divider()
        Button(L10n.text("删除", "Delete"), role: .destructive) {
            deletionController.begin(.prompt(id: prompt.id, name: prompt.name))
        }
        .accessibilityIdentifier("menu.deletePromptMenuItem")
    }

    private var folderSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(L10n.text("分类", "Folders"), systemImage: "folder")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            let rootFolders = viewModel.folders.filter { $0.parentId == nil }
            ForEach(rootFolders) { folder in
                FolderRowView(
                    folder: folder,
                    allFolders: viewModel.folders,
                    promptCounts: viewModel.folderPromptCounts,
                    onMovePromptIds: { promptIds, folderId in
                        Task { await viewModel.move(promptIds: promptIds, to: folderId) }
                    }
                )
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.bubble")
                .font(.title)
                .foregroundStyle(.quaternary)
            Text(L10n.text("暂无提示词", "No Prompts Yet"))
                .font(.body)
                .foregroundStyle(.secondary)
            Text(L10n.text("点击 + 创建第一条提示词", "Click + to create your first prompt."))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private func retryState(_ error: UserFacingError, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(error.title, systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                .font(.caption.weight(.semibold))
            Text(error.message)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button(L10n.text("重试", "Retry"), action: action)
                .controlSize(.small)
        }
        .accessibilityIdentifier("menu.retryState")
    }

    private var footer: some View {
        HStack {
            SettingsLink {
                Image(systemName: "gear")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("设置", "Settings"))
            .help(L10n.text("设置", "Settings"))

            Spacer()

            Button {
                openWindow(value: PromptEditorRoute.new)
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityIdentifier("menu.newPromptButton")
            .accessibilityLabel(L10n.text("新建提示词", "New Prompt"))
            .buttonStyle(.plain)
            .help(L10n.text("新建提示词", "New Prompt"))

            Divider()
                .frame(height: 12)

            Button(L10n.text("退出", "Quit")) {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .font(.caption)
        }
        .padding(12)
    }
}

@MainActor
struct MenuBarDependencies {
    let viewModel: MenuBarViewModel
    let deletionController: MenuBarDeletionController

    static func live(appState: AppState) -> Self {
        make(appState: appState)
    }

    private static func make(
        appState: AppState,
        searchAction: MenuBarViewModel.SearchAction? = nil,
        observationProvider: MenuBarViewModel.ObservationProvider? = nil,
        toggleFavoriteAction: MenuBarViewModel.PromptIDAction? = nil,
        duplicateAction: MenuBarViewModel.PromptAction? = nil,
        moveAction: MenuBarViewModel.MoveAction? = nil,
        deleteAction: MenuBarDeletionController.DeleteAction? = nil
    ) -> Self {
        let promptRepo = appState.promptRepo
        return Self(
            viewModel: MenuBarViewModel(
                observer: appState.observer,
                searchEngine: appState.searchEngine,
                dbWriter: appState.dbWriter,
                searchAction: searchAction,
                observationProvider: observationProvider,
                toggleFavoriteAction: toggleFavoriteAction,
                duplicateAction: duplicateAction,
                moveAction: moveAction
            ),
            deletionController: MenuBarDeletionController(
                deleteAction: deleteAction ?? { ids in try await promptRepo.delete(ids: ids) }
            )
        )
    }

    #if UI_TEST_HOST
    static func uiTest(appState: AppState) -> Self {
        switch UITestLaunchConfiguration.current?.failureFixture {
        case .search:
            return make(
                appState: appState,
                searchAction: { _ in throw UITestFixtureError.injected }
            )
        case .observation:
            return make(
                appState: appState,
                observationProvider: {
                    AsyncThrowingStream { $0.finish(throwing: UITestFixtureError.injected) }
                }
            )
        case .mutation:
            return make(
                appState: appState,
                toggleFavoriteAction: { _ in throw UITestFixtureError.injected },
                duplicateAction: { _ in throw UITestFixtureError.injected },
                moveAction: { _, _ in throw UITestFixtureError.injected }
            )
        case .deletion:
            return make(
                appState: appState,
                deleteAction: { _ in throw UITestFixtureError.injected }
            )
        default:
            return make(appState: appState)
        }
    }
    #endif
}

#if UI_TEST_HOST
private enum UITestFixtureError: Error { case injected }
#endif

// MARK: - Actions

private extension MenuBarView {
    private func copyPrompt(_ prompt: Prompt) {
        appState.clipboard.copy(prompt.content)
        clipboardHistory.record(prompt: prompt)
        copiedPromptId = prompt.id
        Task {
            do {
                try await appState.promptRepo.incrementUseCount(id: prompt.id)
            } catch {
                logger.error("Use-count update failed after copy: \(error.localizedDescription)")
            }
        }
        scheduleCopyConfirmationReset(for: prompt.id)
    }

    private func scheduleCopyConfirmationReset(for id: String) {
        #if UI_TEST_HOST
        guard UITestLaunchConfiguration.current == nil else { return }
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedPromptId == id {
                copiedPromptId = nil
            }
        }
    }

    private var deletionAlertBinding: Binding<MenuBarDeletionAlert?> {
        Binding {
            if deletionController.isDeleting {
                return nil
            }
            if let error = viewModel.userFacingError {
                return .failure(error, deletion: nil)
            }
            if let deletionError = deletionController.error {
                return .failure(deletionError, deletion: deletionController.pendingDeletion)
            }
            return deletionController.pendingDeletion.map(MenuBarDeletionAlert.confirmation)
        } set: { newValue in
            guard newValue == nil else { return }
            if viewModel.userFacingError != nil {
                viewModel.dismissUserFacingError()
            } else {
                deletionController.dismiss()
            }
        }
    }

    private func confirmPromptDeletion(_ approvedDeletion: PendingDeletion) {
        Task {
            await deletionController.confirm(approvedDeletion)
            if deletionController.pendingDeletion == nil {
                viewModel.search()
            }
        }
    }

    private func cancelPromptDeletion() {
        deletionController.dismiss()
    }
}

private enum MenuBarDeletionAlert: Identifiable {
    case confirmation(PendingDeletion)
    case failure(UserFacingError, deletion: PendingDeletion?)

    var id: String {
        switch self {
        case let .confirmation(deletion): "confirmation:\(deletion.id)"
        case let .failure(error, deletion): "failure:\(error.id):\(deletion?.id ?? "action")"
        }
    }
}
