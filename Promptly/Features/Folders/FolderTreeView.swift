import SwiftUI

struct FolderTreeView: View {
    let folders: [Folder]
    let promptCounts: [String: Int]
    @Binding var selectedFolderId: String?
    let onCreateFolder: () -> Void

    private var rootFolders: [Folder] {
        folders.filter { $0.parentId == nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(L10n.text("分类", "Folders"), systemImage: "folder")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    onCreateFolder()
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("新建分类", "New Folder"))
                .help(L10n.text("新建分类", "New Folder"))
            }

            if rootFolders.isEmpty {
                Text(L10n.text("暂无分类", "No Folders"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 4)
            } else {
                ForEach(rootFolders) { folder in
                    selectableFolderRow(folder)
                }
            }
        }
    }

    private func selectableFolderRow(_ folder: Folder) -> some View {
        FolderRowView(
            folder: folder,
            allFolders: folders,
            promptCounts: promptCounts,
            onSelect: { selectedFolder in
                selectedFolderId = selectedFolderId == selectedFolder.id ? nil : selectedFolder.id
            },
            selectedFolderId: selectedFolderId
        )
    }
}
