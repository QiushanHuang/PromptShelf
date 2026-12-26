import AppKit
import GRDB
import SwiftUI

/// Shared library surface for menu bar, shortcut and notch entry.
struct LauncherView: View {
    @StateObject private var viewModel: LauncherViewModel
    @State private var folders: [Folder] = []
    @State private var pendingDelete: Prompt?
    @State private var libraryError: (any Error)?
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
        .alert(L10n.text("删除提示词？", "Delete Prompt?"), isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button(L10n.text("删除", "Delete"), role: .destructive) {
                if let prompt = pendingDelete { viewModel.deletePrompt(prompt) }
                pendingDelete = nil
            }
            Button(L10n.text("取消", "Cancel"), role: .cancel) { pendingDelete = nil }
        } message: { Text(verbatim: deleteMessage) }
        .alert(L10n.text("操作未完成", "Action Failed"), isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button(L10n.text("好", "OK")) { viewModel.actionError = nil }
        } message: { Text(verbatim: viewModel.actionError?.message ?? "") }
        .shelfPasteAlert(for: viewModel)
    }
}

extension LauncherView {
    private var selectedFolder: String? { viewModel.selectedFolderId }
    private var deleteMessage: String {
        guard let prompt = pendingDelete else { return "" }
        return PendingDeletion.prompt(id: prompt.id, name: prompt.name).message
    }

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
                Text(verbatim: currentScopeTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("launcher.scopeTitle")
                if !viewModel.isSearching && viewModel.searchError == nil && libraryError == nil {
                    Text(viewModel.visibleResults.count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(PromptScope.countLabel(viewModel.visibleResults.count))
                }
                if let tag = viewModel.topicTag {
                    LauncherTopicFilter(title: tag) {
                        viewModel.topicTag = nil
                        viewModel.filterChanged()
                    }
                }
                Spacer(minLength: 8)
                Button(action: openWorkspace) {
                    Label(L10n.text("工作台", "Workbench"), systemImage: "rectangle.split.3x1")
                }
                .accessibilityIdentifier("launcher.workspace")
                .help(L10n.text("在工作台中继续编辑", "Continue editing in Workbench"))
                .shelfAction()
                if !showsEmptyCreateAction {
                    Button { openPrompt(newPromptRoute) } label: {
                        Label(L10n.text("新建提示词", "New Prompt"), systemImage: "plus")
                    }
                    .accessibilityIdentifier("launcher.newPrompt")
                    .shelfAction()
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(L10n.text("搜索提示词", "Search prompts"), text: Binding(
                    get: { viewModel.query }, set: viewModel.searchLauncher
                ))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .accessibilityLabel(L10n.text("搜索提示词", "Search prompts"))
                    .accessibilityIdentifier("launcher.searchField")
                    .help(L10n.text("搜索当前范围内的标题、正文、标签和分类", "Search titles, text, tags, and folders in this view"))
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
                    .accessibilityLabel(L10n.text("清除搜索", "Clear Search"))
                    .accessibilityIdentifier("launcher.clearSearch")
                    .help(L10n.text("清除搜索", "Clear Search"))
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
                .accessibilityLabel(scope.accessibilityTitle)
                .accessibilityIdentifier("launcher.scope.\(scope.rawValue)")
            }
            Divider().padding(.top, 6)
            HStack(spacing: 4) {
                Text(L10n.text("分类", "Folders")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Button { openFolder(.new) } label: {
                    Image(systemName: "plus").frame(width: 28, height: 28)
                }
                .accessibilityLabel(L10n.text("新建分类", "New Folder"))
                .help(L10n.text("新建分类", "New Folder"))
                .accessibilityIdentifier("launcher.newFolder")
                Button {
                    viewModel.dismiss()
                    WindowOpener.openFolderManagement()
                } label: {
                    Text(L10n.text("管理", "Manage"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 32, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.text("管理分类", "Manage Folders"))
                .accessibilityIdentifier("launcher.manageFolders")
                .help(L10n.text("管理分类", "Manage Folders"))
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
                            Button(L10n.text("新建子分类…", "New Subfolder…")) {
                                openFolder(.newInFolder(folderId: entry.folder.id))
                            }
                            Button(L10n.text("编辑分类…", "Edit Folder…")) { openFolder(.edit(folderId: entry.folder.id)) }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                SettingsLink { Label(L10n.text("设置", "Settings"), systemImage: "gearshape") }
                    .accessibilityLabel(L10n.text("设置", "Settings"))
                    .help(L10n.text("设置", "Settings"))
                Spacer()
                Menu {
                    Button(L10n.text("关于 PromptShelf", "About PromptShelf")) { NSApp.orderFrontStandardAboutPanel(nil) }
                    Divider()
                    Button(L10n.text("退出 PromptShelf", "Quit PromptShelf")) { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuIndicator(.hidden)
                .accessibilityLabel(L10n.text("应用菜单", "App Menu"))
                .help(L10n.text("应用菜单", "App Menu"))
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
                Text(L10n.text("无法读取提示词库", "Couldn’t Load the Prompt Library")).font(.headline)
                Button(L10n.text("重试", "Retry")) {
                    self.libraryError = nil
                    libraryObservation += 1
                }
                .help(libraryError.localizedDescription)
            } else if viewModel.isSearching {
                ProgressView().accessibilityLabel(L10n.text("正在搜索", "Searching"))
            } else if viewModel.searchError != nil {
                Text(L10n.text("搜索失败", "Search Failed")).font(.headline)
                Button(L10n.text("重试", "Retry")) { viewModel.retrySearch() }
                    .help(L10n.text("重新搜索当前范围", "Search this view again"))
            } else {
                Image(systemName: hasQuery ? "magnifyingglass" : viewModel.scope.symbol)
                    .font(.system(size: 25, weight: .regular))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(hasQuery ? L10n.text("没有匹配项", "No Matches") : viewModel.scope.emptyTitle)
                    .font(.headline)
                if hasQuery {
                    HStack(spacing: 8) {
                        Button(L10n.text("清除搜索", "Clear Search")) {
                            viewModel.searchLauncher("")
                            searchFocused = true
                        }
                        .accessibilityIdentifier("launcher.emptyClearSearch")
                        if selectedFolder != nil || viewModel.scope != .all {
                            Button(L10n.text("搜索全部", "Search All")) { selectScope(.all) }
                        }
                    }
                } else if viewModel.scope != .all {
                    Button(L10n.text("查看全部", "Show All")) { selectScope(.all) }
                } else {
                    Button { openPrompt(newPromptRoute) } label: {
                        Label(L10n.text("新建提示词", "New Prompt"), systemImage: "plus")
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
                    Text(verbatim: prompt.name)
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
                    .accessibilityLabel(prompt.isFavorite ? L10n.text("取消置顶", "Unpin") : L10n.text("置顶", "Pin"))
                    .help(prompt.isFavorite ? L10n.text("取消置顶", "Unpin") : L10n.text("置顶", "Pin"))
                    Menu { promptActions(prompt) } label: {
                        Image(systemName: "ellipsis").frame(width: 24, height: 28)
                            .accessibilityLabel(L10n.text("更多操作", "More Actions"))
                    }
                    .menuIndicator(.hidden)
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel(L10n.text("更多操作", "More Actions"))
                    .help(L10n.text("更多操作", "More Actions"))
                }
                let details = [viewModel.selectedResult?.folderName].compactMap { $0 } + prompt.tags
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: "  ·  "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .help(details.joined(separator: "  ·  "))
                        .padding(.top, 4)
                }
                ScrollView {
                    Text(verbatim: prompt.content)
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
                    Button { viewModel.editSelected() } label: { Label(L10n.text("编辑", "Edit"), systemImage: "pencil") }
                        .help(L10n.text("编辑提示词（⌘E）", "Edit Prompt (⌘E)"))
                        .disabled(viewModel.isSearching)
                        .shelfAction()
                    Spacer()
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(L10n.text("快捷键说明", "Keyboard Shortcuts"))
                        .help(LauncherWindow.shortcutHelp)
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
        Button(L10n.text("复制", "Copy")) { viewModel.selectedResultId = prompt.id; viewModel.copySelected() }
        Button(L10n.text("编辑", "Edit")) { openPrompt(.edit(promptId: prompt.id)) }
        Button(prompt.isFavorite ? L10n.text("取消置顶", "Unpin") : L10n.text("置顶", "Pin")) { viewModel.togglePin(prompt) }
            .accessibilityIdentifier("launcher.pinMenuItem")
        if prompt.isFavorite {
            Button(L10n.text("置顶上移", "Move Pin Up")) { viewModel.movePin(prompt, direction: -1) }
            Button(L10n.text("置顶下移", "Move Pin Down")) { viewModel.movePin(prompt, direction: 1) }
        }
        Divider()
        Button(L10n.text("创建副本", "Duplicate")) { viewModel.duplicatePrompt(prompt) }
        Button(L10n.text("删除…", "Delete…"), role: .destructive) { pendingDelete = prompt }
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
            libraryError = error
        }
    }
}
