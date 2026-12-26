import GRDB
import SwiftUI

struct FolderManagementView: View {
    @Environment(\.openWindow) private var openWindow
    @StateObject private var deletion: PromptViewModel
    @State private var folders: [Folder] = []
    @State private var loadError: (any Error)?
    @State private var moveError: (any Error)?
    @State private var observationGeneration = 0
    @State private var isMoving = false
    @State private var isLoading = true
    @State private var hoveredFolderID: String?
    @State private var query = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let folderRepo: FolderRepository
    private let promptRepo: PromptRepository

    init(folderRepo: FolderRepository, promptRepo: PromptRepository) {
        self.folderRepo = folderRepo
        self.promptRepo = promptRepo
        _deletion = StateObject(wrappedValue: PromptViewModel(
            promptRepo: promptRepo, dbWriter: promptRepo.databaseWriter
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if isLoading {
                ProgressView()
                    .accessibilityLabel(L10n.text("正在读取分类", "Loading folders"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError {
                VStack(spacing: 12) {
                    Text(L10n.text("无法读取分类", "Couldn’t Load Folders"))
                    Button(L10n.text("重试", "Retry")) {
                        isLoading = true
                        observationGeneration += 1
                    }
                    .help(loadError.localizedDescription)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if folders.isEmpty {
                ContentUnavailableView(L10n.text("暂无分类", "No Folders"), systemImage: "folder")
            } else if filteredEntries.isEmpty {
                VStack(spacing: 12) {
                    Text(L10n.text("没有匹配的分类", "No Matching Folders")).font(.headline)
                    Button(L10n.text("清除搜索", "Clear Search")) { query = "" }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredEntries, id: \.folder.id) { entry in
                            folderRow(entry.folder, depth: entry.depth)
                        }
                    }
                    .padding(12)
                }
                .accessibilityIdentifier("folders.managementList")
            }
            if deletion.pendingFolderPreparation != nil, deletion.userFacingError == nil {
                ProgressView(L10n.text("正在检查删除范围…", "Checking which items will be affected…"))
                    .controlSize(.small)
                    .padding(8)
            }
            if let moveError {
                Text(L10n.text("移动失败。", "Couldn’t move the folder.") + " " + moveError.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(12)
            }
        }
        .frame(minWidth: 460, minHeight: 400)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: observationGeneration) { await observeFolders() }
        .alert(item: deletionAlert) { alert($0) }
    }

    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var filteredEntries: [(folder: Folder, depth: Int)] {
        let all = FolderHierarchy.orderedEntries(in: folders)
        guard !searchText.isEmpty else { return all }
        return all.filter { $0.folder.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(L10n.text("搜索分类", "Search folders"), text: $query)
                    .textFieldStyle(.plain)
                    .accessibilityLabel(L10n.text("搜索分类", "Search folders"))
                    .accessibilityIdentifier("folders.search")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.text("清除搜索", "Clear Search"))
                    .help(L10n.text("清除搜索", "Clear Search"))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
            Button {
                openWindow(value: FolderEditorRoute.new)
            } label: {
                Label(L10n.text("新建分类", "New Folder"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("folders.newFolder")
        }
        .padding(16)
    }

    private func folderRow(_ folder: Folder, depth: Int) -> some View {
        HStack(spacing: 8) {
            Button {
                openWindow(value: FolderEditorRoute.edit(folderId: folder.id))
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(folderTint(folder))
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(verbatim: folder.name).lineLimit(1)
                    if !searchText.isEmpty, let parent = folders.first(where: { $0.id == folder.parentId }) {
                        Text(verbatim: parent.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.leading, searchText.isEmpty ? CGFloat(min(depth, 8)) * 14 : 0)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.text("编辑分类：\(folder.name)", "Edit folder “\(folder.name)”"))
            .accessibilityLabel(L10n.text("编辑分类：\(folder.name)", "Edit folder “\(folder.name)”"))
            .accessibilityIdentifier("folders.row.\(folder.id)")
            Menu { actions(for: folder) } label: {
                Image(systemName: "ellipsis").frame(width: 28, height: 28)
            }
            .menuIndicator(.hidden)
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(L10n.text("\(folder.name)的操作", "Actions for “\(folder.name)”"))
            .help(L10n.text("子分类、编辑、排序和删除", "Create a subfolder, edit, reorder, or delete"))
            .disabled(isMoving || deletion.isConfirmingDeletion)
        }
        .padding(.horizontal, 8)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(hoveredFolderID == folder.id ? 0.06 : 0))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hoveredFolderID == folder.id)
                .allowsHitTesting(false)
        }
        .onHover { inside in
            if inside { hoveredFolderID = folder.id } else if hoveredFolderID == folder.id { hoveredFolderID = nil }
        }
        .contextMenu { actions(for: folder) }
    }

    private func folderTint(_ folder: Folder) -> Color {
        guard let hex = folder.color else { return .secondary }
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let rgb = UInt32(digits, radix: 16) else { return .secondary }
        return Color(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255
        )
    }

    @ViewBuilder private func actions(for folder: Folder) -> some View {
        Button(L10n.text("新建子分类…", "New Subfolder…")) {
            openWindow(value: FolderEditorRoute.newInFolder(folderId: folder.id))
        }
        Button(L10n.text("编辑分类…", "Edit Folder…")) { openWindow(value: FolderEditorRoute.edit(folderId: folder.id)) }
        Divider()
        Button(L10n.text("上移", "Move Up")) { move(folder, by: -1) }.disabled(isMoving || !canMove(folder, by: -1))
        Button(L10n.text("下移", "Move Down")) { move(folder, by: 1) }.disabled(isMoving || !canMove(folder, by: 1))
        Divider()
        Button(L10n.text("删除…", "Delete…"), role: .destructive) {
            Task { await deletion.prepareFolderDeletion(folder) }
        }
        .disabled(deletion.isConfirmingDeletion)
        .accessibilityIdentifier("folders.deleteFolder")
    }

    private func canMove(_ folder: Folder, by offset: Int) -> Bool {
        let siblings = folders.filter { $0.parentId == folder.parentId }
        guard let index = siblings.firstIndex(where: { $0.id == folder.id }) else { return false }
        return siblings.indices.contains(index + offset)
    }

    private func move(_ folder: Folder, by offset: Int) {
        guard !isMoving else { return }
        isMoving = true
        moveError = nil
        Task {
            defer { isMoving = false }
            do {
                try await folderRepo.moveAmongSiblings(id: folder.id, by: offset)
            } catch {
                moveError = error
            }
        }
    }

    private func observeFolders() async {
        do {
            for try await folders in DatabaseObserver(dbWriter: promptRepo.databaseWriter)
                .observeFolders().values(in: promptRepo.databaseWriter) {
                guard !Task.isCancelled else { return }
                self.folders = folders
                isLoading = false
                loadError = nil
            }
        } catch is CancellationError { } catch {
            isLoading = false
            loadError = error
        }
    }

    private var deletionAlert: Binding<FolderAlert?> {
        Binding {
            guard !deletion.isConfirmingDeletion else { return nil }
            if let error = deletion.userFacingError { return .failure(error) }
            return deletion.pendingDeletion.map(FolderAlert.confirm)
        } set: { item in
            if item == nil { deletion.cancelDeletion() }
        }
    }

    private func alert(_ item: FolderAlert) -> Alert {
        switch item {
        case let .confirm(target):
            return Alert(
                title: Text(target.title),
                message: Text(target.message),
                primaryButton: .destructive(Text(L10n.text("删除", "Delete"))) {
                    Task { await deletion.confirmDeletion(target) }
                },
                secondaryButton: .cancel(Text(L10n.text("取消", "Cancel"))) { deletion.cancelDeletion() }
            )
        case let .failure(error):
            let target = deletion.pendingDeletion
            let preparation = deletion.pendingFolderPreparation
            return Alert(
                title: Text(L10n.text("分类操作未完成", "Folder Action Failed")),
                message: Text(error.message),
                primaryButton: .default(Text(L10n.text("重试", "Retry"))) {
                    Task { await deletion.retryDeletion(approvedDeletion: target, preparation: preparation) }
                },
                secondaryButton: .cancel(Text(L10n.text("取消", "Cancel"))) { deletion.cancelDeletion() }
            )
        }
    }

    private enum FolderAlert: Identifiable {
        case confirm(PendingDeletion)
        case failure(UserFacingError)

        var id: String {
            switch self {
            case let .confirm(item): "confirm:\(item.id)"
            case let .failure(error): "failure:\(error.id)"
            }
        }
    }
}
