import SwiftUI

/// Native selection menu; paths keep equally named nested folders distinguishable.
struct FolderMenuPicker: View {
    @Binding var selection: String?
    let folders: [Folder]
    let isLoading: Bool
    var onCreateFolder: (() -> Void)?

    private var selectedPath: String {
        guard let selection, let folder = folders.first(where: { $0.id == selection }) else {
            return L10n.text("未分类", "Unfiled")
        }
        return path(for: folder)
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(L10n.text("分类", "Folder")).frame(width: 44, alignment: .leading)
            Menu {
                Button { selection = nil } label: {
                    selectionLabel(L10n.text("未分类", "Unfiled"), selected: selection == nil)
                }
                if !folders.isEmpty {
                    Divider()
                    ForEach(orderedFolders, id: \.id) { folder in
                        Button { selection = folder.id } label: {
                            selectionLabel(path(for: folder), selected: selection == folder.id)
                        }
                    }
                }
                if let onCreateFolder {
                    Divider()
                    Button(L10n.text("新建分类…", "New Folder…"), systemImage: "folder.badge.plus", action: onCreateFolder)
                }
            } label: {
                HStack {
                    Text(verbatim: selectedPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                }
            }
            .menuStyle(.borderedButton)
            .disabled(isLoading)
            .accessibilityLabel(L10n.text("分类", "Folder"))
            .accessibilityValue(selectedPath)
            .accessibilityIdentifier("promptEditor.folderPicker")
        }
        .font(.callout)
    }

    @ViewBuilder private func selectionLabel(_ text: String, selected: Bool) -> some View {
        if selected {
            Label { Text(verbatim: text) } icon: { Image(systemName: "checkmark") }
        } else {
            Text(verbatim: text)
        }
    }

    private var orderedFolders: [Folder] {
        var result: [Folder] = []
        var visited = Set<String>()
        func append(_ folder: Folder) {
            guard visited.insert(folder.id).inserted else { return }
            result.append(folder)
            for child in folders where child.parentId == folder.id { append(child) }
        }
        for root in folders where root.parentId == nil { append(root) }
        for folder in folders where !visited.contains(folder.id) { append(folder) }
        return result
    }

    private func path(for folder: Folder) -> String {
        var names = [folder.name]
        var parentId = folder.parentId
        var visited: Set<String> = [folder.id]
        while let id = parentId, visited.insert(id).inserted,
              let parent = folders.first(where: { $0.id == id }) {
            names.insert(parent.name, at: 0)
            parentId = parent.parentId
        }
        return names.joined(separator: " / ")
    }
}
