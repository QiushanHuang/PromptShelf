import AppKit
import SwiftUI

enum PromptEditorRoute: Hashable, Codable {
    case new
    case newInFolder(folderId: String)
    case edit(promptId: String)
}

enum FolderEditorRoute: Hashable, Codable {
    case new
    case newInFolder(folderId: String)
    case edit(folderId: String)
}

struct WorkspacePresentation: Encodable, Equatable {
    enum Mode: String, Encodable { case current, notes, editor }

    let mode: Mode
    let promptID: String?
}

@MainActor
enum WindowOpener {
    private static var openWindowAction: OpenWindowAction?
    private static var workspaceAction: ((WorkspacePresentation) -> Void)?

    static func registerWorkspace(_ action: @escaping (WorkspacePresentation) -> Void) {
        workspaceAction = action
    }

    static func openWorkspace(promptID: String? = nil, mode: WorkspacePresentation.Mode = .current) {
        workspaceAction?(WorkspacePresentation(mode: mode, promptID: promptID))
    }

    static func register(_ action: OpenWindowAction) {
        openWindowAction = action
    }

    static func openPromptEditor(route: PromptEditorRoute) {
        guard let action = openWindowAction else {
            assertionFailure("WindowOpener not registered. Call register() in onAppear.")
            return
        }
        action(value: route)
    }

    static func openFolderManagement() {
        guard let action = openWindowAction else { return }
        action(id: "folder-management")
        NSApp.activate(ignoringOtherApps: true)
    }

    static func openFolderEditor(route: FolderEditorRoute) {
        guard let action = openWindowAction else {
            assertionFailure("WindowOpener not registered. Call register() in onAppear.")
            return
        }
        action(value: route)
    }
}
