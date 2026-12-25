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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @FocusState private var searchFocused: Bool
    @State private var libraryError: String?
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
        .opacity(reduceMotion || revealed ? 1 : 0.84)
        .offset(y: reduceMotion || revealed ? 0 : -5)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { revealed = true }
        }
        .task(id: focusSearch) {
            guard focusSearch else { searchFocused = false; return }
            // The entry and the expanded shelf share an NSPanel. Let AppKit
            // install the field editor before requesting keyboard focus.
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            if !Task.isCancelled { searchFocused = true }
        }
        .alert("提示词已复制", isPresented: Binding(
            get: { viewModel.pasteFallbackError != nil },
            set: { if !$0 { viewModel.dismissPasteFallback() } }
        )) {
            Button("手动粘贴", role: .cancel) { viewModel.dismissPasteFallback() }
            Button("打开辅助功能设置") { AccessibilityService.shared.openAccessibilitySettings() }
        } message: { Text("自动粘贴需要辅助功能权限。你也可以返回原应用，按 ⌘V 粘贴。") }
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
                TextField("搜索提示词", text: Binding(
                    get: { viewModel.query },
                    set: { viewModel.searchNotch($0) }
                ))
                    .textFieldStyle(.plain)
                    .foregroundStyle(Color.white)
                    .focused($searchFocused)
                    .accessibilityLabel("搜索提示词")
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
                    .accessibilityLabel("清除搜索")
                    .accessibilityIdentifier("notch.clearSearch")
                    .help("清除搜索")
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 32)
            .shelfSearchSurface(focused: searchFocused)
            Button { openWorkspace(mode: .notes) } label: {
                Image(systemName: "rectangle.grid.1x2").frame(width: 26, height: 30)
            }
            .accessibilityLabel("连续浏览提示词")
            .accessibilityIdentifier("notch.notes")
            .help("在工作台连续浏览和编辑提示词")
            Button(action: onOpenLibrary) {
                Image(systemName: "rectangle.split.3x1").frame(width: 26, height: 30)
            }
            .accessibilityLabel("打开提示词库")
            .accessibilityIdentifier("notch.openLibrary")
            .help("打开提示词库")
            Button { openWorkspace(mode: .editor) } label: {
                Image(systemName: "square.and.pencil").frame(width: 26, height: 30)
            }
            .accessibilityLabel("打开工作台")
            .accessibilityIdentifier("notch.workspace")
            .help("在分栏中编辑")
            Divider().frame(height: 14)
            Button(action: onClose) {
                Image(systemName: "xmark").frame(width: 24, height: 30)
            }
            .accessibilityLabel("收起")
            .accessibilityIdentifier("notch.close")
            .help("收起（Esc）")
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
                    Text("暂时无法读取提示词")
                    Image(systemName: "info.circle")
                        .help(libraryError ?? viewModel.searchError?.message ?? "")
                        .accessibilityLabel(libraryError ?? viewModel.searchError?.message ?? "读取失败")
                }
                Button("重试") {
                    if libraryError != nil {
                        libraryError = nil
                        observationGeneration += 1
                    }
                    viewModel.retrySearch()
                }
                .accessibilityIdentifier("notch.retrySearch")
                .shelfAction()
            } else if viewModel.isSearching || viewModel.notchNavigation == nil {
                ProgressView().controlSize(.small).accessibilityLabel("正在搜索")
            } else if hasQuery {
                Text("当前范围没有匹配项").foregroundStyle(Color.white.opacity(0.7))
                HStack(spacing: 8) {
                    Button("清除搜索") { viewModel.searchNotch("") }
                        .accessibilityIdentifier("notch.emptyClearSearch")
                    if viewModel.scope != .all || viewModel.notchNavigation?.rootID != nil {
                        Button("搜索全库") { viewModel.selectNotchRoot(nil) }
                    }
                }
                .shelfAction()
            } else {
                Text(viewModel.scope.emptyTitle).foregroundStyle(Color.white.opacity(0.7))
                if viewModel.scope == .all && viewModel.notchNavigation?.rootID == nil {
                    Button("打开提示词库", action: onOpenLibrary)
                        .accessibilityIdentifier("notch.emptyLibrary")
                        .shelfAction()
                } else {
                    Button("查看全库") { viewModel.selectNotchRoot(nil) }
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
            libraryError = "无法读取提示词库：\(error.localizedDescription)"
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
