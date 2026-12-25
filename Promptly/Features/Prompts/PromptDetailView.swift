import OSLog
import SwiftUI

struct PromptDetailView: View {
    @Environment(\.openWindow) private var openWindow

    let prompt: Prompt
    let promptRepo: PromptRepository
    let folderRepo: FolderRepository
    let observer: DatabaseObserver

    @State private var copied = false
    private let logger = Logger(subsystem: "Promptly", category: "PromptDetailView")

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            headerSection
            Divider()
            contentSection
            Divider()
            metadataSection
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Subviews

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(prompt.name)
                        .font(.title3.weight(.semibold))

                    if prompt.isFavorite {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.yellow)
                            .font(.caption)
                    }
                }

                if !prompt.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(prompt.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.blue.opacity(0.1))
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    copyContent()
                } label: {
                    Label(
                        copied ? "Copied" : "复制",
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                }

                Button {
                    openWindow(value: PromptEditorRoute.edit(promptId: prompt.id))
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
            }
        }
    }

    private var contentSection: some View {
        ScrollView {
            Text(prompt.content)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    private var metadataSection: some View {
        HStack(spacing: 16) {
            metadataItem("Created", value: prompt.createdAt.relativeFormatted)
            metadataItem("Modified", value: prompt.updatedAt.relativeFormatted)
            metadataItem("Used", value: "\(prompt.useCount) times")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func metadataItem(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .fontWeight(.medium)
            Text(value)
        }
    }

    // MARK: - Actions

    private func copyContent() {
        ClipboardManager.shared.copy(prompt.content)
        copied = true
        Task {
            do {
                try await promptRepo.incrementUseCount(id: prompt.id)
            } catch {
                logger.error("Use-count update failed after copy: \(error.localizedDescription)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copied = false
        }
    }
}
