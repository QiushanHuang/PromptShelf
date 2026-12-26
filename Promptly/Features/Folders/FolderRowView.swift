import SwiftUI

struct FolderRowView: View {
    let folder: Folder
    let allFolders: [Folder]
    let promptCounts: [String: Int]
    let onMovePromptIds: (([String], String) -> Void)?
    let onSelect: ((Folder) -> Void)?
    let selectedFolderId: String?
    private let ancestorIds: Set<String>

    @State private var isExpanded = false

    init(
        folder: Folder,
        allFolders: [Folder],
        promptCounts: [String: Int],
        onMovePromptIds: (([String], String) -> Void)? = nil,
        onSelect: ((Folder) -> Void)? = nil,
        selectedFolderId: String? = nil,
        ancestorIds: Set<String> = []
    ) {
        self.folder = folder
        self.allFolders = allFolders
        self.promptCounts = promptCounts
        self.onMovePromptIds = onMovePromptIds
        self.onSelect = onSelect
        self.selectedFolderId = selectedFolderId
        self.ancestorIds = ancestorIds
    }

    private var children: [Folder] {
        allFolders.filter {
            $0.parentId == folder.id && $0.id != folder.id && !ancestorIds.contains($0.id)
        }
    }

    private var promptCount: Int {
        promptCounts[folder.id] ?? 0
    }

    private var disclosureTitle: String {
        isExpanded
            ? L10n.text("收起“\(folder.name)”", "Collapse “\(folder.name)”")
            : L10n.text("展开“\(folder.name)”", "Expand “\(folder.name)”")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if !children.isEmpty {
                    Button {
                        isExpanded.toggle()
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("folder.disclosure.\(folder.id)")
                    .accessibilityLabel(disclosureTitle)
                    // The macOS 14 SwiftUI SDK has no public accessibilityExpanded modifier.
                    // Keep the expanded state explicit in the accessibility value.
                    .accessibilityValue(isExpanded ? L10n.text("已展开", "Expanded") : L10n.text("已收起", "Collapsed"))
                    .help(disclosureTitle)
                }

                Button {
                    if let onSelect {
                        onSelect(folder)
                    } else if !children.isEmpty {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill")
                            .font(.caption)
                            .foregroundStyle(folderColor)

                        Text(verbatim: folder.name)
                            .font(.body)
                            .lineLimit(1)

                        Spacer()

                        if promptCount > 0 {
                            Text("\(promptCount)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(.quaternary)
                                .clipShape(Capsule())
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(folder.name)
                .accessibilityValue(
                    selectedFolderId == folder.id ? L10n.text("已选中", "Selected") : L10n.text("未选中", "Not selected")
                )
                .accessibilityAddTraits(selectedFolderId == folder.id ? .isSelected : [])
            }

            if isExpanded {
                ForEach(children) { child in
                    FolderRowView(
                        folder: child,
                        allFolders: allFolders,
                        promptCounts: promptCounts,
                        onMovePromptIds: onMovePromptIds,
                        onSelect: onSelect,
                        selectedFolderId: selectedFolderId,
                        ancestorIds: ancestorIds.union([folder.id])
                    )
                    .padding(.leading, 16)
                }
            }
        }
        .dropDestination(for: String.self) { promptIds, _ in
            guard let onMovePromptIds else { return false }
            onMovePromptIds(promptIds, folder.id)
            return true
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(selectedFolderId == folder.id ? Color.accentColor.opacity(0.1) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var folderColor: Color {
        guard let hex = folder.color else { return .accentColor }
        return Color(hex: hex)
    }
}

private extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)

        let red = Double((int >> 16) & 0xFF) / 255
        let green = Double((int >> 8) & 0xFF) / 255
        let blue = Double(int & 0xFF) / 255

        self.init(red: red, green: green, blue: blue)
    }
}
