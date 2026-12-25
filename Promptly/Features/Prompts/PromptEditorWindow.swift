import AppKit
import SwiftUI

struct PromptEditorWindow: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let route: PromptEditorRoute?

    @State private var loadedPrompt: Prompt?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var resolvedRoute: PromptEditorRoute {
        route ?? .new
    }

    var body: some View {
        Group {
            switch resolvedRoute {
            case .new:
                PromptEditorView(
                    promptRepo: appState.promptRepo,
                    folderRepo: appState.folderRepo,
                    observer: appState.observer
                )

            case let .newInFolder(folderId):
                PromptEditorView(
                    promptRepo: appState.promptRepo,
                    folderRepo: appState.folderRepo,
                    observer: appState.observer,
                    initialFolderId: folderId
                )

            case .edit:
                if isLoading {
                    ProgressView()
                        .accessibilityLabel("正在读取提示词")
                        .frame(minWidth: 560, minHeight: 560)
                } else if let loadedPrompt {
                    PromptEditorView(
                        promptRepo: appState.promptRepo,
                        folderRepo: appState.folderRepo,
                        observer: appState.observer,
                        existingPrompt: loadedPrompt
                    )
                } else {
                    missingPromptView
                }
            }
        }
        .task(id: route) {
            await load(for: resolvedRoute)
        }
    }

    private var missingPromptView: some View {
        VStack(spacing: 12) {
            Text(errorMessage == nil ? "找不到提示词" : "无法读取提示词")
                .font(.headline)
            if let errorMessage {
                Text(errorMessage).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                if errorMessage != nil {
                    Button("重试") { Task { await load(for: resolvedRoute) } }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 560)
    }

    @MainActor
    private func load(for route: PromptEditorRoute) async {
        NSApp.activate(ignoringOtherApps: true)

        errorMessage = nil
        loadedPrompt = nil
        isLoading = false

        guard case let .edit(promptId) = route else {
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            loadedPrompt = try await appState.promptRepo.fetch(id: promptId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
