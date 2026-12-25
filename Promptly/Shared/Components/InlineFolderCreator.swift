import SwiftUI

struct InlineFolderCreator: View {
    @Binding var isPresented: Bool
    let folderRepo: FolderRepository
    var onCreated: ((Folder) -> Void)?

    @State private var folderName = ""
    @StateObject private var saveState = EditorSaveState()
    @FocusState private var isNameFieldFocused: Bool

    private var isValid: Bool {
        !folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("分类名称", text: $folderName)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFieldFocused)
                    .accessibilityLabel("新分类名称")
                    .accessibilityIdentifier("inlineFolder.nameField")
                    .onSubmit { createFolder() }
                Button("创建分类") { createFolder() }
                    .disabled(!isValid || saveState.isSaving)
                Button { isPresented = false } label: {
                    Image(systemName: "xmark").frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("取消新建分类")
                .help("取消新建分类")
                .disabled(saveState.isSaving)
            }
            if let message = saveState.errorMessage {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .onAppear { isNameFieldFocused = true }
    }

    private func createFolder() {
        guard isValid else { return }
        Task {
            let saved = await saveState.submit {
                let folder = try await folderRepo.create(
                    name: folderName.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                onCreated?(folder)
            }
            if saved { isPresented = false }
        }
    }
}
