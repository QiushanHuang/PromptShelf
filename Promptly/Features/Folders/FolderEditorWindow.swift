import AppKit
import SwiftUI

struct FolderEditorWindow: View {
    @EnvironmentObject private var appState: AppState

    let route: FolderEditorRoute?

    @State private var availableFolders: [Folder] = []
    @State private var loadedFolder: Folder?
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var resolvedRoute: FolderEditorRoute {
        route ?? .new
    }

    private var initialParentId: String? {
        if case let .newInFolder(folderId) = resolvedRoute { return folderId }
        return nil
    }

    var body: some View {
        Group {
            switch resolvedRoute {
            case .new, .newInFolder:
                if isLoading {
                    ProgressView()
                        .padding(20)
                } else if let errorMessage {
                    errorView(message: errorMessage)
                } else {
                    FolderEditorView(
                        folderRepo: appState.folderRepo,
                        existingFolder: nil,
                        availableFolders: availableFolders,
                        initialParentId: initialParentId
                    )
                }

            case .edit:
                if isLoading {
                    ProgressView()
                        .padding(20)
                } else if let loadedFolder {
                    FolderEditorView(
                        folderRepo: appState.folderRepo,
                        existingFolder: loadedFolder,
                        availableFolders: availableFolders
                    )
                } else {
                    missingFolderView
                }
            }
        }
        .task(id: route) {
            await load(for: resolvedRoute)
        }
    }

    private var missingFolderView: some View {
        VStack(spacing: 8) {
            Text("找不到分类")
                .font(.headline)
            Text(errorMessage ?? "此分类可能已被删除。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 420, height: 220)
        .padding(20)
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 8) {
            Text("无法读取分类")
                .font(.headline)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 420, height: 220)
        .padding(20)
    }

    @MainActor
    private func load(for route: FolderEditorRoute) async {
        NSApp.activate(ignoringOtherApps: true)

        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        do {
            availableFolders = try await appState.folderRepo.fetchAll()

            switch route {
            case .new, .newInFolder:
                loadedFolder = nil
            case let .edit(folderId):
                loadedFolder = try await appState.folderRepo.fetch(id: folderId)
                if loadedFolder == nil {
                    errorMessage = "此分类已不存在。"
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
