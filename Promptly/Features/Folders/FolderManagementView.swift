import GRDB
import SwiftUI

struct FolderManagementView: View {
    @Environment(\.openWindow) private var openWindow
    @StateObject private var deletion: PromptViewModel
    @State private var folders: [Folder] = []
    @State private var loadError: String?
    @State private var moveError: String?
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
                    .accessibilityLabel("正在读取分类")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError {
                VStack(spacing: 12) {
                    Text("无法读取分类")
                    Button("重试") {
                        isLoading = true
                        observationGeneration += 1
                    }
                    .help(loadError)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if folders.isEmpty {
                ContentUnavailableView("暂无分类", systemImage: "folder")
            } else if filteredEntries.isEmpty {
                VStack(spacing: 12) {
                    Text("没有匹配的分类").font(.headline)
                    Button("清除搜索") { query = "" }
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
                ProgressView("正在检查删除范围…")
                    .controlSize(.small)
                    .padding(8)
            }
            if let moveError {
                Text(moveError)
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
                TextField("搜索分类", text: $query)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("搜索分类")
                    .accessibilityIdentifier("folders.search")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("清除搜索")
                    .help("清除搜索")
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
                Label("新建分类", systemImage: "plus")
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
                    Text(folder.name).lineLimit(1)
                    if !searchText.isEmpty, let parent = folders.first(where: { $0.id == folder.parentId }) {
                        Text(parent.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.leading, searchText.isEmpty ? CGFloat(min(depth, 8)) * 14 : 0)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("编辑分类：\(folder.name)")
            .accessibilityLabel("编辑分类：\(folder.name)")
            .accessibilityIdentifier("folders.row.\(folder.id)")
            Menu { actions(for: folder) } label: {
                Image(systemName: "ellipsis").frame(width: 28, height: 28)
            }
            .menuIndicator(.hidden)
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("\(folder.name)的操作")
            .help("子分类、编辑、排序和删除")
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
        Button("新建子分类…") { openWindow(value: FolderEditorRoute.newInFolder(folderId: folder.id)) }
        Button("编辑分类…") { openWindow(value: FolderEditorRoute.edit(folderId: folder.id)) }
        Divider()
        Button("上移") { move(folder, by: -1) }.disabled(isMoving || !canMove(folder, by: -1))
        Button("下移") { move(folder, by: 1) }.disabled(isMoving || !canMove(folder, by: 1))
        Divider()
        Button("删除…", role: .destructive) {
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
                moveError = "移动失败：\(error.localizedDescription)"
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
            loadError = error.localizedDescription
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
                title: Text("删除分类？"),
                message: Text(deleteMessage(target)),
                primaryButton: .destructive(Text("删除")) { Task { await deletion.confirmDeletion(target) } },
                secondaryButton: .cancel(Text("取消")) { deletion.cancelDeletion() }
            )
        case let .failure(error):
            let target = deletion.pendingDeletion
            let preparation = deletion.pendingFolderPreparation
            return Alert(
                title: Text("分类操作未完成"),
                message: Text(error.message),
                primaryButton: .default(Text("重试")) {
                    Task { await deletion.retryDeletion(approvedDeletion: target, preparation: preparation) }
                },
                secondaryButton: .cancel(Text("取消")) { deletion.cancelDeletion() }
            )
        }
    }

    private func deleteMessage(_ target: PendingDeletion) -> String {
        guard case let .folder(_, name, descendants, prompts) = target else { return target.message }
        return "“\(name)”及其 \(descendants) 个子分类将被删除。"
            + "\(prompts) 条提示词将移至未分类。此操作无法撤销。"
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
