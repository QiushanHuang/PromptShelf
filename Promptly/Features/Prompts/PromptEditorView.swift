import GRDB
import SwiftUI

struct PromptEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let promptRepo: PromptRepository
    let folderRepo: FolderRepository
    let observer: DatabaseObserver
    var existingPrompt: Prompt?
    var initialFolderId: String?

    @State private var name = ""
    @State private var content = ""
    @State private var selectedFolderId: String?
    @State private var tagsText = ""
    @State private var isFavorite = false
    @State private var folders: [Folder] = []
    @State private var isLoadingFolders = true
    @State private var showingFolderCreator = false
    @State private var folderError: (any Error)?
    @State private var observationGeneration = 0
    @State private var confirmingDiscard = false
    @State private var saveConflict = false
    @State private var hasLoaded = false
    @StateObject private var saveState = EditorSaveState()
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case name, content, tags }

    private var isEditing: Bool { existingPrompt != nil }

    private var hasChanges: Bool {
        name != (existingPrompt?.name ?? "")
            || content != (existingPrompt?.content ?? "")
            || selectedFolderId != (existingPrompt?.folderId ?? initialFolderId)
            || tagsText != (existingPrompt?.tags.joined(separator: ", ") ?? "")
            || isFavorite != (existingPrompt?.isFavorite ?? false)
    }

    private var missingFolder: Bool {
        guard let selectedFolderId, !isLoadingFolders, folderError == nil else { return false }
        return !folders.contains(where: { $0.id == selectedFolderId })
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !missingFolder && !showingFolderCreator
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                nameField
                bodyField
                metadata
                if let message = saveState.errorMessage {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Label(message, systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .lineLimit(3)
                            .help(message)
                            .accessibilityIdentifier("promptEditor.saveError")
                        if saveConflict {
                            Button(L10n.text("另存为新提示词", "Save as New Prompt")) { save(asNew: true) }
                                .accessibilityIdentifier("promptEditor.saveAsNew")
                                .disabled(!isValid)
                        }
                    }
                }
            }
            .disabled(saveState.isSaving)
            .padding(20)
            Divider()
            footer
        }
        .frame(minWidth: 560, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            guard !hasLoaded else { return }
            hasLoaded = true
            loadData()
            focusedField = isEditing ? .content : .name
        }
        .task(id: observationGeneration) { await observeFolders() }
        .interactiveDismissDisabled(hasChanges || saveState.isSaving)
        .confirmationDialog(
            L10n.text("放弃未保存的更改？", "Discard Unsaved Changes?"),
            isPresented: $confirmingDiscard,
            titleVisibility: .visible
        ) {
            Button(L10n.text("放弃更改", "Discard Changes"), role: .destructive) { dismiss() }
            Button(L10n.text("继续编辑", "Keep Editing"), role: .cancel) { }
        } message: {
            Text(L10n.text("本次编辑的内容将丢失，无法撤销。", "Your changes to this prompt will be lost. This cannot be undone."))
        }
    }

    private var nameField: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.text("名称", "Name")).font(.callout.weight(.medium))
                TextField("", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 17, weight: .medium))
                    .controlSize(.large)
                    .onSubmit { focusedField = .content }
                    .focused($focusedField, equals: .name)
                    .accessibilityLabel(L10n.text("名称", "Name"))
                    .accessibilityIdentifier("promptEditor.nameField")
            }
            Toggle(isOn: $isFavorite) {
                Image(systemName: isFavorite ? "pin.fill" : "pin")
                    .frame(width: 32, height: 32)
                    .foregroundStyle(isFavorite ? Color.accentColor : .secondary)
            }
            .toggleStyle(.button)
            .buttonStyle(.borderless)
            .accessibilityLabel(L10n.text("置顶", "Pin"))
            .accessibilityValue(isFavorite ? L10n.text("已置顶", "Pinned") : L10n.text("未置顶", "Not pinned"))
            .accessibilityIdentifier("promptEditor.pin")
            .help(isFavorite ? L10n.text("取消置顶", "Unpin") : L10n.text("置顶", "Pin"))
        }
    }

    private var bodyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("正文", "Content")).font(.callout.weight(.medium))
                Spacer()
                let count = content.count
                let total = count.formatted(.number.locale(L10n.locale))
                let characters = count == 1 ? "1 character" : "\(total) characters"
                Text(L10n.text("\(total) 字符", characters))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.text("正文共 \(total) 个字符", "\(characters) in the prompt"))
            }
            TextEditor(text: $content)
                .font(.system(size: 14))
                .lineSpacing(4)
                .focused($focusedField, equals: .content)
                .scrollContentBackground(.hidden)
                .padding(12)
                .frame(minHeight: 130, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(focusedField == .content ? Color.accentColor : Color.primary.opacity(0.12),
                                      lineWidth: focusedField == .content ? 1.5 : 1)
                        .allowsHitTesting(false)
                }
                .accessibilityLabel(L10n.text("正文", "Content"))
                .accessibilityIdentifier("promptEditor.contentEditor")
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 8) {
            FolderMenuPicker(
                selection: $selectedFolderId,
                folders: folders,
                isLoading: isLoadingFolders || folderError != nil,
                onCreateFolder: { showingFolderCreator = true }
            )
            if let folderError {
                HStack(spacing: 8) {
                    Label(L10n.text("无法读取分类", "Couldn’t Load Folders"), systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                        .help(folderError.localizedDescription)
                    Button(L10n.text("重试", "Retry")) { observationGeneration += 1 }
                }
            } else if missingFolder {
                HStack(spacing: 8) {
                    Label(
                        L10n.text("原分类已删除", "The original folder was deleted."),
                        systemImage: "exclamationmark.circle"
                    )
                    .foregroundStyle(.secondary)
                    Button(L10n.text("改为未分类", "Move to Unfiled")) { selectedFolderId = nil }
                }
            }
            if showingFolderCreator {
                InlineFolderCreator(
                    isPresented: $showingFolderCreator,
                    folderRepo: folderRepo,
                    onCreated: { selectedFolderId = $0.id }
                )
            }
            HStack(spacing: 12) {
                Text(L10n.text("标签", "Tags")).frame(width: 44, alignment: .leading)
                TextField("", text: $tagsText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .tags)
                    .onSubmit { focusedField = .content }
                    .accessibilityLabel(L10n.text("标签", "Tags"))
                    .accessibilityHint(L10n.text("多个标签用逗号分隔", "Separate tags with commas."))
                    .accessibilityIdentifier("promptEditor.tagsField")
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .help(L10n.text("多个标签用逗号分隔", "Separate tags with commas."))
                    .accessibilityLabel(L10n.text("标签格式", "Tag Format"))
                    .accessibilityHint(L10n.text("多个标签用逗号分隔", "Separate tags with commas."))
            }
            .font(.callout)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if saveState.isSaving {
                ProgressView().controlSize(.small).accessibilityLabel(L10n.text("保存中", "Saving"))
            }
            Spacer()
            Button(L10n.text("取消", "Cancel")) {
                if hasChanges { confirmingDiscard = true } else { dismiss() }
            }
            .keyboardShortcut(.cancelAction)
            .disabled(saveState.isSaving)
            Button(isEditing ? L10n.text("保存", "Save") : L10n.text("创建提示词", "Create Prompt")) { save() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
                .help(L10n.text("保存提示词（⌘S）", "Save Prompt (⌘S)"))
                .accessibilityIdentifier("promptEditor.saveButton")
                .disabled(!isValid || saveState.isSaving)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func loadData() {
        guard let prompt = existingPrompt else {
            selectedFolderId = initialFolderId
            return
        }
        name = prompt.name
        content = prompt.content
        selectedFolderId = prompt.folderId
        tagsText = prompt.tags.joined(separator: ", ")
        isFavorite = prompt.isFavorite
    }

    private func observeFolders() async {
        let observation = observer.observeFolders()
        isLoadingFolders = true
        folderError = nil
        do {
            for try await observedFolders in observation.values(in: promptRepo.databaseWriter) {
                guard !Task.isCancelled else { return }
                folders = observedFolders
                isLoadingFolders = false
            }
        } catch is CancellationError { } catch {
            guard !Task.isCancelled else { return }
            folderError = error
            isLoadingFolders = false
        }
    }

    private func save(asNew: Bool = false) {
        guard isValid, !saveState.isSaving else { return }
        let original = asNew ? nil : existingPrompt.map(WorkspacePrompt.init)
        let input = WorkspacePrompt(
            id: original?.id ?? UUID().uuidString,
            title: name,
            body: content,
            folder: selectedFolderId ?? "",
            tags: tagsText,
            pinned: isFavorite,
            updated: ""
        )
        saveConflict = false
        Task {
            let saved = await saveState.submit {
                do {
                    let store = WorkspaceStore(writer: promptRepo.databaseWriter)
                    _ = try await store.save(input, original: original, syncPin: true)
                } catch WorkspaceStoreError.changedPrompt {
                    saveConflict = true
                    throw WorkspaceStoreError.changedPrompt
                }
            }
            if saved { dismiss() }
        }
    }
}

@MainActor
final class EditorSaveState: ObservableObject {
    @Published private(set) var isSaving = false
    @Published private var saveError: (any Error)?

    var errorMessage: String? { saveError?.localizedDescription }

    func submit(_ action: () async throws -> Void) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            try await action()
            return true
        } catch {
            saveError = error
            return false
        }
    }
}
