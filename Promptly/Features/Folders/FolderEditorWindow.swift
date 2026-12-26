import AppKit
import SwiftUI

struct FolderEditorWindow: View {
    @EnvironmentObject private var appState: AppState

    let route: FolderEditorRoute?

    @State private var availableFolders: [Folder] = []
    @State private var loadedFolder: Folder?
    @State private var isLoading = false
    @State private var loadError: (any Error)?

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
                        .accessibilityLabel(L10n.text("正在读取分类", "Loading folders"))
                        .padding(20)
                } else if let loadError {
                    errorView(message: loadError.localizedDescription)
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
                        .accessibilityLabel(L10n.text("正在读取分类", "Loading folders"))
                        .padding(20)
                } else if let loadError {
                    errorView(message: loadError.localizedDescription)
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
            Text(L10n.text("找不到分类", "Folder Not Found"))
                .font(.headline)
            Text(L10n.text("此分类已不存在。", "This folder no longer exists."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 420, height: 220)
        .padding(20)
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 8) {
            Text(L10n.text("无法读取分类", "Couldn’t Load Folders"))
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

        loadError = nil
        isLoading = true
        defer { isLoading = false }

        do {
            availableFolders = try await appState.folderRepo.fetchAll()

            switch route {
            case .new, .newInFolder:
                loadedFolder = nil
            case let .edit(folderId):
                loadedFolder = try await appState.folderRepo.fetch(id: folderId)
            }
        } catch {
            loadError = error
        }
    }
}
