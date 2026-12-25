import AppKit
import GRDB
import SwiftUI

/// Shared library surface for menu bar, shortcut and notch entry.
struct LauncherView: View {
    @StateObject private var viewModel: LauncherViewModel
    @State private var folders: [Folder] = []
    @State private var pendingDelete: Prompt?
    @State private var libraryError: String?
    @State private var libraryObservation = 0
    @State private var windowVisible = true
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var scheme

    init(viewModel: LauncherViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 168)
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                if viewModel.visibleResults.isEmpty || libraryError != nil {
                    emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 0) {
                        resultList
                            .frame(width: 224)
                            .background(Color.primary.opacity(0.02))
                        Divider()
                        preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(width: 820, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .background(PanelKeyboardRouter(viewModel: viewModel) { visible in
            if windowVisible != visible { windowVisible = visible }
        })
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .task(id: windowVisible ? libraryObservation : nil) {
            if windowVisible { await observeLibrary() }
        }
        .onAppear {
            viewModel.onEditPrompt = { prompt in WindowOpener.openPromptEditor(route: .edit(promptId: prompt.id)) }
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: viewModel.presentationGeneration) {
            if windowVisible { libraryObservation += 1 }
            searchFocused = false
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: selectedFolder) {
            if selectedFolder == nil || folders.contains(where: { $0.id == selectedFolder }) { applyFilter() }
        }
        .onChange(of: viewModel.scope) { viewModel.filterChanged() }
        .alert("删除提示词？", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("删除", role: .destructive) {
                if let prompt = pendingDelete { viewModel.deletePrompt(prompt) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: { Text("“\(pendingDelete?.name ?? "")”将被永久删除，无法撤销。") }
        .alert("操作未完成", isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button("好") { viewModel.actionError = nil }
        } message: { Text(viewModel.actionError ?? "") }
        .alert("提示词已复制", isPresented: Binding(
            get: { viewModel.pasteFallbackError != nil },
            set: { if !$0 { viewModel.dismissPasteFallback() } }
        )) {
            Button("打开辅助功能设置") { AccessibilityService.shared.openAccessibilitySettings() }
            Button("手动粘贴", role: .cancel) { viewModel.dismissPasteFallback() }
        } message: { Text("自动粘贴需要辅助功能权限。你也可以返回原应用，按 ⌘V 粘贴。") }
    }

}

extension LauncherView {
    private var selectedFolder: String? { viewModel.selectedFolderId }

    private var currentScopeTitle: String {
        guard let name = folders.first(where: { $0.id == selectedFolder })?.name else { return viewModel.scope.title }
        return viewModel.scope == .all ? name : name + " · " + viewModel.scope.title
    }

    private func selectScope(_ scope: PromptScope) {
        viewModel.selectedFolderId = nil
        viewModel.topicTag = nil
        viewModel.folderFilter = nil
        viewModel.scope = scope
        viewModel.filterChanged()
    }

    private func openPrompt(_ route: PromptEditorRoute) {
        viewModel.dismiss()
        WindowOpener.openPromptEditor(route: route)
    }

    private func openFolder(_ route: FolderEditorRoute) {
        viewModel.dismiss()
        WindowOpener.openFolderEditor(route: route)
    }

    private var newPromptRoute: PromptEditorRoute {
        selectedFolder.map { .newInFolder(folderId: $0) } ?? .new
    }

    private var hasQuery: Bool {
        !viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showsEmptyCreateAction: Bool {
        libraryError == nil && viewModel.searchError == nil && !hasQuery
            && viewModel.scope == .all && viewModel.visibleResults.isEmpty && !viewModel.isSearching
    }

    private func openWorkspace() {
        let selectedID = viewModel.isSearching ? nil : viewModel.selectedResult?.id
        viewModel.dismiss()
        WindowOpener.openWorkspace(promptID: selectedID)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(currentScopeTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("launcher.scopeTitle")
                if !viewModel.isSearching && viewModel.searchError == nil && libraryError == nil {
                    Text(viewModel.visibleResults.count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(viewModel.visibleResults.count) 条提示词")
                }
                if let tag = viewModel.topicTag {
                    LauncherTopicFilter(title: tag) {
                        viewModel.topicTag = nil
                        viewModel.filterChanged()
                    }
                }
                Spacer(minLength: 8)
                Button(action: openWorkspace) {
                    Label("工作台", systemImage: "rectangle.split.3x1")
                }
                .accessibilityIdentifier("launcher.workspace")
                .help("在工作台中继续编辑")
                .shelfAction()
                if !showsEmptyCreateAction {
                    Button { openPrompt(newPromptRoute) } label: {
                        Label("新建提示词", systemImage: "plus")
                    }
                    .accessibilityIdentifier("launcher.newPrompt")
                    .shelfAction()
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("搜索提示词", text: Binding(get: { viewModel.query }, set: viewModel.searchLauncher))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .accessibilityLabel("搜索提示词")
                    .accessibilityIdentifier("launcher.searchField")
                    .help("搜索当前范围内的标题、正文、标签和分类")
                    .onSubmit { viewModel.copySelected() }
                if hasQuery {
                    Button {
                        viewModel.searchLauncher("")
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("清除搜索")
                    .accessibilityIdentifier("launcher.clearSearch")
                    .help("清除搜索")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .shelfSearchSurface(focused: searchFocused)
        }
        .padding(16)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up.fill")
                    .foregroundStyle(ShelfPalette.accent(for: scheme))
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text("PromptShelf").font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            ForEach(PromptScope.allCases) { scope in
                Button { selectScope(scope) } label: {
                    ShelfNavigationRow(
                        title: scope.title,
                        icon: scope.symbol,
                        selected: selectedFolder == nil && viewModel.scope == scope
                    )
                }
                .accessibilityLabel(scope == .recent ? scope.title : scope.title + "提示词")
                .accessibilityIdentifier("launcher.scope.\(scope.rawValue)")
            }
            Divider().padding(.top, 6)
            HStack(spacing: 4) {
                Text("分类").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Button { openFolder(.new) } label: {
                    Image(systemName: "plus").frame(width: 28, height: 28)
                }
                .accessibilityLabel("新建分类")
                .help("新建分类")
                .accessibilityIdentifier("launcher.newFolder")
                Button {
                    viewModel.dismiss()
                    WindowOpener.openFolderManagement()
                } label: {
                    Text("管理")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 32, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("管理分类")
                .accessibilityIdentifier("launcher.manageFolders")
                .help("管理分类")
            }
            .padding(.leading, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(FolderHierarchy.orderedEntries(in: folders), id: \.folder.id) { entry in
                        Button {
                            viewModel.scope = .all
                            viewModel.topicTag = nil
                            viewModel.selectedFolderId = entry.folder.id
                            applyFilter()
                        } label: {
                            ShelfNavigationRow(
                                title: entry.folder.name,
                                icon: selectedFolder == entry.folder.id ? "folder.fill" : "folder",
                                selected: selectedFolder == entry.folder.id,
                                depth: entry.depth
                            )
                        }
                        .help(entry.folder.name)
                        .accessibilityAddTraits(selectedFolder == entry.folder.id ? [.isSelected] : [])
                        .contextMenu {
                            Button("新建子分类…") { openFolder(.newInFolder(folderId: entry.folder.id)) }
                            Button("编辑分类…") { openFolder(.edit(folderId: entry.folder.id)) }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                SettingsLink { Label("设置", systemImage: "gearshape") }
                    .accessibilityLabel("设置")
                    .help("设置")
                Spacer()
                Menu {
                    Button("关于 PromptShelf") { NSApp.orderFrontStandardAboutPanel(nil) }
                    Divider()
                    Button("退出 PromptShelf") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuIndicator(.hidden)
                .accessibilityLabel("应用菜单")
                .help("应用菜单")
                .fixedSize()
            }.padding(8)
        }
        .buttonStyle(.plain)
        .padding(12)
    }

}

extension LauncherView {
    private var emptyState: some View {
        VStack(spacing: 12) {
            if let libraryError {
                Text("无法读取提示词库").font(.headline)
                Button("重试") {
                    self.libraryError = nil
                    libraryObservation += 1
                }
                .help(libraryError)
            } else if viewModel.isSearching {
                ProgressView().accessibilityLabel("正在搜索")
            } else if let error = viewModel.searchError {
                Text("搜索失败").font(.headline)
                Button("重试") { viewModel.retrySearch() }.help(error.message)
            } else {
                Image(systemName: hasQuery ? "magnifyingglass" : viewModel.scope.symbol)
                    .font(.system(size: 25, weight: .regular))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(hasQuery ? "没有匹配项" : viewModel.scope.emptyTitle)
                    .font(.headline)
                if hasQuery {
                    HStack(spacing: 8) {
                        Button("清除搜索") {
                            viewModel.searchLauncher("")
                            searchFocused = true
                        }
                        .accessibilityIdentifier("launcher.emptyClearSearch")
                        if selectedFolder != nil || viewModel.scope != .all {
                            Button("搜索全部") { selectScope(.all) }
                        }
                    }
                } else if viewModel.scope != .all {
                    Button("查看全部") { selectScope(.all) }
                } else {
                    Button { openPrompt(newPromptRoute) } label: {
                        Label("新建提示词", systemImage: "plus")
                    }
                    .shelfAction(prominent: true)
                    .accessibilityIdentifier("launcher.newPrompt")
                }
            }
        }
        .padding(24)
    }

    private var resultList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(viewModel.visibleResults) { result in
                        LauncherResultRow(
                            result: result,
                            isSelected: result.id == viewModel.selectedResultId,
                            query: viewModel.query,
                            identifier: "promptRow.\(result.id)",
                            compact: false,
                            canCopy: !viewModel.isSearching,
                            onSelect: {
                                viewModel.selectedResultId = result.id
                                searchFocused = true
                            },
                            onCopy: {
                                viewModel.selectedResultId = result.id
                                viewModel.copySelected()
                            }
                        )
                        .contextMenu { promptActions(result.prompt) }
                        .id(result.id)
                    }
                }.padding(8)
            }
            .onChange(of: viewModel.selectedResultId) { _, value in
                if let value { proxy.scrollTo(value) }
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let prompt = viewModel.selectedResult?.prompt {
                HStack(alignment: .top, spacing: 8) {
                    Text(prompt.name)
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(2)
                        .help(prompt.name)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { viewModel.togglePin(prompt) } label: {
                        Image(systemName: prompt.isFavorite ? "pin.fill" : "pin").frame(width: 28, height: 28)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(prompt.isFavorite ? ShelfPalette.accent(for: scheme) : .secondary)
                    .accessibilityLabel(prompt.isFavorite ? "取消置顶" : "置顶")
                    .help(prompt.isFavorite ? "取消置顶" : "置顶")
                    Menu { promptActions(prompt) } label: {
                        Image(systemName: "ellipsis").frame(width: 24, height: 28)
                            .accessibilityLabel("更多操作")
                    }
                    .menuIndicator(.hidden)
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("更多操作")
                    .help("更多操作")
                }
                let details = [viewModel.selectedResult?.folderName].compactMap { $0 } + prompt.tags
                if !details.isEmpty {
                    Text(details.joined(separator: "  ·  "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .help(details.joined(separator: "  ·  "))
                        .padding(.top, 4)
                }
                ScrollView {
                    Text(prompt.content)
                        .font(.system(size: 14))
                        .lineSpacing(5)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("launcher.previewContent")
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .id(prompt.id)
                .padding(.vertical, 16)
                Divider()
                HStack(spacing: 8) {
                    Button { viewModel.editSelected() } label: { Label("编辑", systemImage: "pencil") }
                        .help("编辑提示词（⌘E）")
                        .disabled(viewModel.isSearching)
                        .shelfAction()
                    Spacer()
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("快捷键说明")
                        .help("↵ 复制\n⇧↵ 自动粘贴\n⌘E 编辑\n↑↓ 选择\nEsc 收起")
                    ShelfCopyButton(
                        confirmed: viewModel.showCopyConfirmation,
                        compact: false,
                        action: viewModel.copySelected
                    )
                    .accessibilityIdentifier("launcher.copy")
                    .disabled(viewModel.isSearching)
                }
                .padding(.top, 12)
            }
        }
        .padding(20)
    }

    @ViewBuilder private func promptActions(_ prompt: Prompt) -> some View {
        Button("复制") { viewModel.selectedResultId = prompt.id; viewModel.copySelected() }
        Button("编辑") { openPrompt(.edit(promptId: prompt.id)) }
        Button(prompt.isFavorite ? "取消置顶" : "置顶") { viewModel.togglePin(prompt) }
            .accessibilityIdentifier("launcher.pinMenuItem")
        if prompt.isFavorite {
            Button("置顶上移") { viewModel.movePin(prompt, direction: -1) }
            Button("置顶下移") { viewModel.movePin(prompt, direction: 1) }
        }
        Divider()
        Button("创建副本") { viewModel.duplicatePrompt(prompt) }
        Button("删除…", role: .destructive) { pendingDelete = prompt }
    }

    private func applyFilter() {
        guard let selectedFolder else {
            viewModel.folderFilter = nil
            viewModel.filterChanged()
            return
        }
        let children = Dictionary(grouping: folders, by: \.parentId)
        var ids: Set<String> = [selectedFolder]
        var queue = [selectedFolder]
        while let id = queue.popLast() {
            for child in children[id, default: []] where ids.insert(child.id).inserted {
                queue.append(child.id)
            }
        }
        viewModel.folderFilter = ids
        viewModel.filterChanged()
    }

    private func observeLibrary() async {
        let observation = DatabaseObserver(dbWriter: viewModel.databaseWriter).observeLibraryFolders()
        do {
            let updates = observation.values(in: viewModel.databaseWriter, bufferingPolicy: .bufferingNewest(1))
            for try await value in updates {
                guard !Task.isCancelled else { return }
                libraryError = nil
                viewModel.libraryUnavailable = false
                folders = value
                if let selectedFolder, !value.contains(where: { $0.id == selectedFolder }) {
                    viewModel.selectedFolderId = nil
                    viewModel.topicTag = nil
                }
                applyFilter()
                viewModel.refreshResults()
            }
        } catch is CancellationError { } catch {
            viewModel.libraryUnavailable = true
            libraryError = "无法读取提示词库：\(error.localizedDescription)"
        }
    }
}
