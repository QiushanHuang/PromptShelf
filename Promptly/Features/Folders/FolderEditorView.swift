import AppKit
import SwiftUI

struct FolderEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let folderRepo: FolderRepository
    let existingFolder: Folder?
    let availableFolders: [Folder]
    var initialParentId: String?

    @FocusState private var nameFocused: Bool
    @State private var name = ""
    @State private var parentId: String?
    @State private var colorHex = ""
    @StateObject private var saveState = EditorSaveState()
    @State private var confirmingDiscard = false
    @State private var hasLoaded = false

    private var isEditing: Bool { existingFolder != nil }

    private var hasChanges: Bool {
        name != (existingFolder?.name ?? "")
            || colorHex != (existingFolder?.color ?? "")
            || parentId != normalizedParentId(existingFolder?.parentId ?? initialParentId)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var descendantIds: Set<String> {
        guard let existingFolder else { return [] }

        let childrenByParentId = Dictionary(grouping: availableFolders, by: \.parentId)
        var visited = Set<String>()
        var queue = [existingFolder.id]

        while let currentId = queue.popLast() {
            let children = childrenByParentId[currentId] ?? []
            for child in children where visited.insert(child.id).inserted {
                queue.append(child.id)
            }
        }

        return visited
    }

    private var parentCandidates: [Folder] {
        guard let existingFolder else { return availableFolders }
        let descendants = descendantIds
        return availableFolders.filter {
            $0.id != existingFolder.id && !descendants.contains($0.id)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            form.disabled(saveState.isSaving)
            Divider()
            footer
        }
        .frame(width: 420, height: 220)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            guard !hasLoaded else { return }
            hasLoaded = true
            load()
            nameFocused = true
        }
        .interactiveDismissDisabled(hasChanges || saveState.isSaving)
        .confirmationDialog(
            L10n.text("放弃未保存的更改？", "Discard Unsaved Changes?"),
            isPresented: $confirmingDiscard,
            titleVisibility: .visible
        ) {
            Button(L10n.text("放弃更改", "Discard Changes"), role: .destructive) { dismiss() }
            Button(L10n.text("继续编辑", "Keep Editing"), role: .cancel) { }
        } message: {
            Text(L10n.text("本次编辑的分类信息将丢失，无法撤销。", "Your changes to this folder will be lost. This cannot be undone."))
        }
    }

    private var form: some View {
        Form {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(colorSelection.wrappedValue)
                    .accessibilityHidden(true)
                TextField(L10n.text("名称", "Name"), text: $name)
                    .accessibilityIdentifier("folderEditor.nameField")
                    .focused($nameFocused)
            }

            Picker(L10n.text("上级分类", "Parent Folder"), selection: $parentId) {
                Text(L10n.text("顶层", "Top Level")).tag(String?.none)
                ForEach(parentCandidates) { folder in
                    Text(verbatim: path(for: folder)).tag(Optional(folder.id))
                }
            }
            .accessibilityIdentifier("folderEditor.parentPicker")
            .help(parentCandidates.first(where: { $0.id == parentId }).map(path(for:)) ?? L10n.text("顶层", "Top Level"))

            HStack {
                ColorPicker(L10n.text("颜色", "Color"), selection: colorSelection, supportsOpacity: false)
                    .accessibilityIdentifier("folderEditor.colorPicker")
                if !colorHex.isEmpty {
                    Button { colorHex = "" } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 24, height: 24)
                    }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(L10n.text("恢复默认分类颜色", "Restore Default Folder Color"))
                        .help(L10n.text("恢复默认颜色", "Restore Default Color"))
                }
            }
            if let message = saveState.errorMessage {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("folderEditor.saveError")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(.horizontal, 8)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if saveState.isSaving { ProgressView().controlSize(.small).accessibilityLabel(L10n.text("保存中", "Saving")) }
            Spacer()
            Button(L10n.text("取消", "Cancel")) {
                if hasChanges { confirmingDiscard = true } else { dismiss() }
            }
            .keyboardShortcut(.cancelAction)
            .disabled(saveState.isSaving)

            Button(isEditing ? L10n.text("保存", "Save") : L10n.text("创建分类", "Create Folder")) { save() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("folderEditor.saveButton")
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid || saveState.isSaving)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func load() {
        parentId = availableFolders.contains(where: { $0.id == initialParentId }) ? initialParentId : nil
        if let folder = existingFolder {
            name = folder.name
            parentId = normalizedParentId(folder.parentId)
            colorHex = folder.color ?? ""
        }
    }

    private func save() {
        guard isValid else { return }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedColor = colorHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let color: String? = trimmedColor.isEmpty ? nil : trimmedColor
        let selectedParentId = normalizedParentId(parentId)

        Task {
            let saved = await saveState.submit {
                if var folder = existingFolder {
                    folder.name = trimmedName
                    folder.parentId = selectedParentId
                    folder.color = color
                    try await folderRepo.update(folder)
                } else {
                    _ = try await folderRepo.create(name: trimmedName, parentId: selectedParentId, color: color)
                }
            }
            if saved { dismiss() }
        }
    }

    private var colorSelection: Binding<Color> {
        Binding {
            let hex = colorHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard hex.count == 6, let rgb = UInt32(hex, radix: 16) else { return .accentColor }
            return Color(
                red: Double((rgb >> 16) & 255) / 255,
                green: Double((rgb >> 8) & 255) / 255,
                blue: Double(rgb & 255) / 255
            )
        } set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            colorHex = String(
                format: "#%02X%02X%02X",
                Int((rgb.redComponent * 255).rounded()),
                Int((rgb.greenComponent * 255).rounded()),
                Int((rgb.blueComponent * 255).rounded())
            )
        }
    }

    private func path(for folder: Folder) -> String {
        var names = [folder.name]
        var parentId = folder.parentId
        var seen: Set<String> = [folder.id]
        while let id = parentId, seen.insert(id).inserted,
              let parent = availableFolders.first(where: { $0.id == id }) {
            names.insert(parent.name, at: 0)
            parentId = parent.parentId
        }
        return names.joined(separator: " / ")
    }

    private func normalizedParentId(_ id: String?) -> String? {
        guard let id else { return nil }
        return parentCandidates.contains(where: { $0.id == id }) ? id : nil
    }
}
