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
    @State private var folderError: String?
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
                            Button("另存为新提示词") { save(asNew: true) }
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
        .confirmationDialog("放弃未保存的更改？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("放弃更改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) { }
        } message: {
            Text("本次编辑的内容将丢失，无法撤销。")
        }
    }

    private var nameField: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("名称").font(.callout.weight(.medium))
                TextField("", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 17, weight: .medium))
                    .controlSize(.large)
                    .onSubmit { focusedField = .content }
                    .focused($focusedField, equals: .name)
                    .accessibilityLabel("名称")
                    .accessibilityIdentifier("promptEditor.nameField")
            }
            Toggle(isOn: $isFavorite) {
                Image(systemName: isFavorite ? "pin.fill" : "pin")
                    .frame(width: 32, height: 32)
                    .foregroundStyle(isFavorite ? Color.accentColor : .secondary)
            }
            .toggleStyle(.button)
            .buttonStyle(.borderless)
            .accessibilityLabel("置顶")
            .accessibilityValue(isFavorite ? "已置顶" : "未置顶")
            .accessibilityIdentifier("promptEditor.pin")
            .help(isFavorite ? "取消置顶" : "置顶")
        }
    }

    private var bodyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("正文").font(.callout.weight(.medium))
                Spacer()
                Text("\(content.count.formatted()) 字符")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("正文共 \(content.count) 个字符")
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
                .accessibilityLabel("正文")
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
                    Label("无法读取分类", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                        .help(folderError)
                    Button("重试") { observationGeneration += 1 }
                }
            } else if missingFolder {
                HStack(spacing: 8) {
                    Label("原分类已删除", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                    Button("改为未分类") { selectedFolderId = nil }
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
                Text("标签").frame(width: 44, alignment: .leading)
                TextField("", text: $tagsText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .tags)
                    .onSubmit { focusedField = .content }
                    .accessibilityLabel("标签")
                    .accessibilityHint("多个标签用逗号分隔")
                    .accessibilityIdentifier("promptEditor.tagsField")
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .help("多个标签用逗号分隔")
                    .accessibilityLabel("标签格式")
                    .accessibilityHint("多个标签用逗号分隔")
            }
            .font(.callout)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if saveState.isSaving {
                ProgressView().controlSize(.small).accessibilityLabel("保存中")
            }
            Spacer()
            Button("取消") {
                if hasChanges { confirmingDiscard = true } else { dismiss() }
            }
            .keyboardShortcut(.cancelAction)
            .disabled(saveState.isSaving)
            Button(isEditing ? "保存" : "创建提示词") { save() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
                .help("保存提示词（⌘S）")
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
            folderError = error.localizedDescription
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
    @Published private(set) var errorMessage: String?

    func submit(_ action: () async throws -> Void) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await action()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
