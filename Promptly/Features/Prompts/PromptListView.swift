import SwiftUI

struct PromptListView: View {
    @Environment(\.openWindow) private var openWindow
    @StateObject private var viewModel = PromptViewModel()
    let promptRepo: PromptRepository
    let folderRepo: FolderRepository
    let observer: DatabaseObserver
    let folderId: String?

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()

            if let error = viewModel.observationError {
                observationErrorState(error)
                if !viewModel.prompts.isEmpty {
                    Divider()
                    promptList
                }
            } else if viewModel.prompts.isEmpty {
                emptyState
            } else {
                promptList
            }
        }
        .onAppear { viewModel.startObserving(folderId: folderId) }
        .onDisappear { viewModel.stopObserving() }
        .alert(item: alertItemBinding) { item in
            switch item {
            case let .deletion(deletion):
                Alert(
                    title: Text(deletion.title),
                    message: Text(deletion.message),
                    primaryButton: .destructive(Text("删除")) {
                        Task { await viewModel.confirmDeletion(deletion) }
                    },
                    secondaryButton: .cancel {
                        viewModel.cancelDeletion()
                    }
                )
            case let .error(error, deletion, preparation):
                Alert(
                    title: Text(error.title),
                    message: Text(error.message),
                    primaryButton: error.operation == .deletePrompt || error.operation == .deleteFolder
                        ? .default(Text("重试")) {
                            Task {
                                await viewModel.retryDeletion(
                                    approvedDeletion: deletion,
                                    preparation: preparation
                                )
                            }
                        }
                        : .default(Text("好")) { viewModel.dismissUserFacingError() },
                    secondaryButton: .cancel(Text("取消")) {
                        if error.operation == .deletePrompt || error.operation == .deleteFolder {
                            viewModel.cancelDeletion()
                        } else {
                            viewModel.dismissUserFacingError()
                        }
                    }
                )
            }
        }
    }

    // MARK: - Subviews

    private var toolbar: some View {
        HStack {
            Picker("Sort", selection: $viewModel.sortOrder) {
                ForEach(PromptViewModel.SortOrder.allCases, id: \.self) { order in
                    Text(order.rawValue).tag(order)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 160)
            .onChange(of: viewModel.sortOrder) { _, newValue in
                viewModel.applySortOrder(newValue)
            }

            Spacer()

            Button {
                openWindow(value: PromptEditorRoute.new)
            } label: {
                Label("新建提示词", systemImage: "plus")
            }
        }
        .padding(8)
    }

    private var promptList: some View {
        List(viewModel.prompts, selection: $viewModel.selectedPromptIds) { prompt in
            promptRow(prompt)
                .contextMenu { contextMenu(for: prompt) }
        }
        .listStyle(.inset)
    }

    private func promptRow(_ prompt: Prompt) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(prompt.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                if prompt.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(.yellow)
                }

                Spacer()

                Text(prompt.updatedAt.relativeFormatted)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Text(prompt.content)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            if !prompt.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(prompt.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.blue.opacity(0.1))
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func contextMenu(for prompt: Prompt) -> some View {
        Button("复制") {
            ClipboardManager.shared.copy(prompt.content)
        }
        Button("编辑") {
            openWindow(value: PromptEditorRoute.edit(promptId: prompt.id))
        }
        Button(prompt.isFavorite ? "取消置顶" : "置顶") {
            Task { await viewModel.toggleFavorite(prompt) }
        }
        Button("复制为新条目") {
            Task { await viewModel.duplicatePrompt(prompt) }
        }
        Divider()
        Button("删除", role: .destructive) {
            Task { await viewModel.deletePrompt(prompt) }
        }
    }

    private var emptyState: some View {
        EmptyStateView(
            icon: "text.bubble",
            title: "No Prompts",
            message: "Create your first prompt to get started",
            actionTitle: "新建提示词"
        ) {
            openWindow(value: PromptEditorRoute.new)
        }
    }

    private func observationErrorState(_ error: UserFacingError) -> some View {
        ContentUnavailableView {
            Label(error.title, systemImage: "exclamationmark.arrow.triangle.2.circlepath")
        } description: {
            Text(error.message)
        } actions: {
            Button("重试") { viewModel.retryObservation() }
        }
        .accessibilityIdentifier("prompts.observationError")
    }

    private var alertItemBinding: Binding<PromptListAlertItem?> {
        Binding {
            if viewModel.isConfirmingDeletion {
                return nil
            }
            if let error = viewModel.userFacingError {
                return .error(
                    error,
                    deletion: viewModel.pendingDeletion,
                    preparation: viewModel.pendingFolderPreparation
                )
            }
            return viewModel.pendingDeletion.map(PromptListAlertItem.deletion)
        } set: { newValue in
            guard newValue == nil else { return }
            if viewModel.userFacingError != nil {
                viewModel.dismissUserFacingError()
            } else {
                viewModel.cancelDeletion()
            }
        }
    }
}

private enum PromptListAlertItem: Identifiable {
    case deletion(PendingDeletion)
    case error(
        UserFacingError,
        deletion: PendingDeletion?,
        preparation: FolderDeletionPreparation?
    )

    var id: String {
        switch self {
        case let .deletion(deletion): "deletion:\(deletion.id)"
        case let .error(error, _, _): "error:\(error.id)"
        }
    }
}
