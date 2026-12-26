import AppKit
import GRDB
import SwiftUI

/// The compact retrieval surface shares search, ordering and copy behavior with the library.
/// Its window owns the camera clearance, expansion and focus policy.
struct NotchShelfView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let focusSearch: Bool
    let onOpenLibrary: () -> Void
    let onClose: () -> Void
    var preview: NotchPreviewPresenter?

    @FocusState private var searchFocused: Bool
    @State private var libraryError: (any Error)?
    @State private var observationGeneration = 0

    var body: some View {
        let matches = viewModel.visibleResults
        return VStack(spacing: 6) {
            header
            if let navigation = viewModel.notchNavigation {
                NotchShelfControls(
                    model: viewModel,
                    navigation: navigation,
                    canCopy: libraryError == nil && !matches.isEmpty,
                    focus: { searchFocused = focusSearch }
                )
            }
            if libraryError != nil || viewModel.notchNavigation == nil || matches.isEmpty {
                emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                results(matches)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .frame(width: 440, height: 280)
        .onChange(of: viewModel.query) { preview?.dismiss() }
        .onChange(of: viewModel.scope) { preview?.dismiss() }
        .onChange(of: viewModel.notchNavigation?.rootID) { preview?.dismiss() }
        .onChange(of: viewModel.notchNavigation?.topicID) { preview?.dismiss() }
        .onChange(of: viewModel.showCopyConfirmation) { if viewModel.showCopyConfirmation { preview?.dismiss() } }
        .foregroundStyle(Color.white)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .task(id: observationGeneration) { await observeLibrary() }
        .task(id: focusSearch) {
            guard focusSearch else { searchFocused = false; return }
            // The entry and the expanded shelf share an NSPanel. Let AppKit
            // install the field editor before requesting keyboard focus.
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            if !Task.isCancelled { searchFocused = true }
        }
        .shelfPasteAlert(for: viewModel)
    }

    private var hasQuery: Bool {
        !viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func openWorkspace(mode: WorkspacePresentation.Mode = .current) {
        let selectedID = viewModel.isSearching ? nil : viewModel.selectedResult?.id
        onClose()
        WindowOpener.openWorkspace(promptID: selectedID, mode: mode)
    }

    private var header: some View {
        HStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.white.opacity(0.7))
                    .accessibilityHidden(true)
                TextField(L10n.text("搜索提示词", "Search prompts"), text: Binding(
                    get: { viewModel.query },
                    set: { viewModel.searchNotch($0) }
                ))
                    .textFieldStyle(.plain)
                    .foregroundStyle(Color.white)
                    .focused($searchFocused)
                    .accessibilityLabel(L10n.text("搜索提示词", "Search prompts"))
                    .accessibilityIdentifier("notch.search")
                    .onSubmit { viewModel.copySelected() }
                if hasQuery {
                    Button {
                        viewModel.searchNotch("")
                        searchFocused = focusSearch
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.white.opacity(0.7))
                            .frame(width: 24, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("清除搜索", "Clear Search"))
                    .accessibilityIdentifier("notch.clearSearch")
                    .help(L10n.text("清除搜索", "Clear Search"))
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 32)
            .shelfSearchSurface(focused: searchFocused)
            Button { openWorkspace(mode: .notes) } label: {
                Image(systemName: "rectangle.grid.1x2").frame(width: 26, height: 30)
            }
            .accessibilityLabel(L10n.text("连续浏览提示词", "Browse Prompts"))
            .accessibilityIdentifier("notch.notes")
            .help(L10n.text("在工作台连续浏览和编辑提示词", "Browse and edit prompts in Workbench"))
            Button(action: onOpenLibrary) {
                Image(systemName: "rectangle.split.3x1").frame(width: 26, height: 30)
            }
            .accessibilityLabel(L10n.text("打开提示词库", "Open Prompt Library"))
            .accessibilityIdentifier("notch.openLibrary")
            .help(L10n.text("打开提示词库", "Open Prompt Library"))
            Button { openWorkspace(mode: .editor) } label: {
                Image(systemName: "square.and.pencil").frame(width: 26, height: 30)
            }
            .accessibilityLabel(L10n.text("打开工作台", "Open Workbench"))
            .accessibilityIdentifier("notch.workspace")
            .help(L10n.text("在分栏中编辑", "Edit in Split View"))
            Divider().frame(height: 14)
            Button(action: onClose) {
                Image(systemName: "xmark").frame(width: 24, height: 30)
            }
            .accessibilityLabel(L10n.text("收起", "Collapse"))
            .accessibilityIdentifier("notch.close")
            .help(L10n.text("收起（Esc）", "Collapse (Esc)"))
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
    }

    private func results(_ matches: [SearchResult]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(NumberedResults(items: matches)) { entry in
                        let result = entry.result
                        NotchResultRow(
                            result: result,
                            index: entry.index,
                            selected: result.id == viewModel.selectedResultId,
                            query: viewModel.query,
                            enabled: !viewModel.isSearching,
                            select: {
                                viewModel.selectedResultId = result.id
                                searchFocused = focusSearch
                            },
                            copy: {
                                viewModel.selectedResultId = result.id
                                viewModel.copySelected()
                            }
                        )
                        .background {
                            if let preview {
                                NotchPreviewAnchor(
                                    prompt: result.prompt,
                                    preview: preview,
                                    enabled: !viewModel.isSearching
                                )
                            }
                        }
                        .id(result.id)
                    }
                }
                .background { NotchResultsAnchor().accessibilityHidden(true) }
            }
            .scrollIndicators(.automatic)
            .onChange(of: viewModel.selectedResultId) { _, selection in
                if let selection { proxy.scrollTo(selection) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            if libraryError != nil || viewModel.searchError != nil {
                HStack(spacing: 6) {
                    Text(L10n.text("暂时无法读取提示词", "Couldn’t Load Prompts"))
                    let detail = libraryError?.localizedDescription
                        ?? L10n.text("搜索失败，请重试。", "Couldn’t complete the search. Try again.")
                    Image(systemName: "info.circle")
                        .help(detail)
                        .accessibilityLabel(detail)
                }
                Button(L10n.text("重试", "Retry")) {
                    if libraryError != nil {
                        libraryError = nil
                        observationGeneration += 1
                    }
                    viewModel.retrySearch()
                }
                .accessibilityIdentifier("notch.retrySearch")
                .shelfAction()
            } else if viewModel.isSearching || viewModel.notchNavigation == nil {
                ProgressView().controlSize(.small).accessibilityLabel(L10n.text("正在搜索", "Searching"))
            } else if hasQuery {
                Text(L10n.text("当前范围没有匹配项", "No matches in this view")).foregroundStyle(Color.white.opacity(0.7))
                HStack(spacing: 8) {
                    Button(L10n.text("清除搜索", "Clear Search")) { viewModel.searchNotch("") }
                        .accessibilityIdentifier("notch.emptyClearSearch")
                    if viewModel.scope != .all || viewModel.notchNavigation?.rootID != nil {
                        Button(L10n.text("搜索全库", "Search All Prompts")) { viewModel.selectNotchRoot(nil) }
                    }
                }
                .shelfAction()
            } else {
                Text(viewModel.scope.emptyTitle).foregroundStyle(Color.white.opacity(0.7))
                if viewModel.scope == .all && viewModel.notchNavigation?.rootID == nil {
                    Button(L10n.text("打开提示词库", "Open Prompt Library"), action: onOpenLibrary)
                        .accessibilityIdentifier("notch.emptyLibrary")
                        .shelfAction()
                } else {
                    Button(L10n.text("查看全库", "Show All Prompts")) { viewModel.selectNotchRoot(nil) }
                        .shelfAction()
                }
            }
        }
        .font(.system(size: 13))
    }

    private func observeLibrary() async {
        let observation = DatabaseObserver(dbWriter: viewModel.databaseWriter).observeLibraryFolders()
        do {
            let updates = observation.values(in: viewModel.databaseWriter, bufferingPolicy: .bufferingNewest(1))
            for try await folders in updates {
                guard !Task.isCancelled else { return }
                libraryError = nil
                viewModel.libraryUnavailable = false
                viewModel.refreshNotchFolders(folders)
                viewModel.refreshResults()
            }
        } catch is CancellationError { } catch {
            viewModel.libraryUnavailable = true
            libraryError = error
        }
    }
}

/// Collection storage is shared with the model. Do not materialize a complete
/// enumerated array just to draw shortcut hints for the first five rows.
struct NumberedResults: RandomAccessCollection {
    struct Entry: Identifiable {
        let index: Int
        let result: SearchResult
        var id: String { result.id }
    }

    let items: [SearchResult]
    var startIndex: Int { items.startIndex }
    var endIndex: Int { items.endIndex }
    subscript(position: Int) -> Entry { Entry(index: position, result: items[position]) }
}
