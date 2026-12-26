import AppKit
import GRDB
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@MainActor
final class WorkspaceWindow: NSObject {
    private weak var state: AppState?
    private let store: WorkspaceStore
    private let websiteDataStore: WKWebsiteDataStore
    private var window: NSWindow?
    private var web: WKWebView?
    private var pageURL: URL?
    private var observation: Task<Void, Never>?
    private var pendingPresentation: WorkspacePresentation?
    private var nativeSettingsWindow: NSWindow?
    private var resetGeneration = 0
    private lazy var refresh = WorkspaceRefresh { [weak self] in
        self?.web?.evaluateJavaScript("window.dispatchEvent(new Event('promptshelf-library-changed'))")
    }

    init(state: AppState, websiteDataStore: WKWebsiteDataStore? = nil) {
        self.state = state
        self.websiteDataStore = websiteDataStore ?? .default()
        store = WorkspaceStore(writer: state.dbWriter)
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(libraryReset),
            name: Notification.Name("PromptShelf.LibraryReset"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateLanguage), name: .promptShelfLanguageDidChange, object: nil
        )
    }

    @objc private func updateLanguage() {
        // Keep the mounted editor, selection and autosave queue alive.
        web?.evaluateJavaScript(L10n.snapshot.script)
    }

    @objc private func libraryReset() {
        resetGeneration += 1
        pendingPresentation = nil
        refresh.reset()
        web?.evaluateJavaScript("window.dispatchEvent(new Event('promptshelf-reset'))")
    }

    func show(presentation: WorkspacePresentation? = nil) {
        // A normal Dock reopen during page load must preserve a pending explicit jump.
        if let presentation { pendingPresentation = presentation }
        guard let window = windowForPresentation() else { return }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        updateVisibility()
        if pendingPresentation != nil { refresh.invalidate() }
    }

    func windowForPresentation() -> NSWindow? {
        if let window { return window }
        guard let url = Bundle.main.url(forResource: "PromptShelf-Workspace", withExtension: "html") else {
            let alert = NSAlert()
            alert.messageText = L10n.text("无法打开 PromptShelf 工作台", "Can’t Open the PromptShelf Workbench")
            alert.informativeText = L10n.text("应用中缺少工作台文件。", "The app is missing its workbench file.")
            alert.addButton(withTitle: L10n.text("好", "OK"))
            alert.runModal()
            return nil
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore
        configuration.userContentController.addUserScript(WKUserScript(
            source: L10n.snapshot.script, injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "workspace")
        let web = WKWebView(frame: .zero, configuration: configuration)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "PromptShelf"
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .windowBackgroundColor
        window.contentMinSize = NSSize(width: 680, height: 520)
        window.isReleasedWhenClosed = false
        window.contentView = web
        window.center()
        if websiteDataStore.isPersistent { window.setFrameAutosaveName("PromptShelf.Workspace") }
        self.window = window
        window.delegate = self
        self.web = web
        pageURL = url
        web.navigationDelegate = self
        web.uiDelegate = self
        web.loadFileURL(url, allowingReadAccessTo: url)
        observeLibrary()
        return window
    }

    private func observeLibrary() {
        guard let state else { return }
        let writer = state.dbWriter
        let changes = state.observer.observeWorkspaceChanges()
        observation = Task { [weak self] in
            do {
                for try await _ in changes.values(in: writer, bufferingPolicy: .bufferingNewest(1)) {
                    guard !Task.isCancelled else { return }
                    self?.refresh.invalidate()
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.observation = nil
                self?.refresh.invalidate()
            }
        }
    }

    private func updateVisibility() {
        guard let window else { return }
        let visible = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        refresh.setVisible(visible)
        if visible && observation == nil { observeLibrary() }
    }

    func canQuit() -> Bool {
        guard window?.isDocumentEdited == true else { return true }
        let alert = NSAlert()
        alert.messageText = L10n.text("工作台还有未保存的更改", "Unsaved Changes in the Workbench")
        alert.informativeText = L10n.text("退出后，尚未写入本机的编辑内容会丢失。", "Quitting will discard unsaved edits.")
        alert.addButton(withTitle: L10n.text("继续编辑", "Keep Editing"))
        alert.addButton(withTitle: L10n.text("仍要退出", "Quit Anyway"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func showApplicationSettings() {
        guard let state else { return }
        let existing = NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }
        if let existing {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        if nativeSettingsWindow == nil {
            nativeSettingsWindow = SettingsView.makeWindow(state: state)
        }
        if nativeSettingsWindow?.isMiniaturized == true { nativeSettingsWindow?.deminiaturize(nil) }
        nativeSettingsWindow?.makeKeyAndOrderFront(nil)
    }
}

extension WorkspaceWindow: NSWindowDelegate {
    func windowDidChangeOcclusionState(_ notification: Notification) { updateVisibility() }
    func windowDidDeminiaturize(_ notification: Notification) { updateVisibility() }
    func windowDidMiniaturize(_ notification: Notification) { refresh.setVisible(false) }
    func windowWillClose(_ notification: Notification) { refresh.setVisible(false) }
}

extension WorkspaceWindow: WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
    ) {
        guard message.frameInfo.isMainFrame,
              message.webView === web,
              message.frameInfo.request.url?.standardizedFileURL == pageURL?.standardizedFileURL,
              let body = message.body as? String,
              body.utf8.count <= 12 * 1024 * 1024 else {
            replyHandler(nil, L10n.text("无效的工作台请求。", "Invalid workbench request."))
            return
        }
        Task {
            do {
                let request = try JSONDecoder().decode(WorkspaceRequest.self, from: Data(body.utf8))
                replyHandler(try await respond(to: request), nil)
            } catch {
                replyHandler(nil, error.localizedDescription)
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        guard webView === web else { return }
        updateLanguage()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame == true,
              action.request.url?.standardizedFileURL == pageURL?.standardizedFileURL else { return .cancel }
        return .allow
    }

    func webView(
        _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo
    ) async -> [URL]? {
        guard frame.isMainFrame, let window else { return nil }
        let panel = NSOpenPanel()
        panel.title = L10n.text("导入提示词", "Import Prompts")
        panel.prompt = L10n.text("选择", "Choose")
        panel.allowedContentTypes = [.json, .plainText, UTType(filenameExtension: "md") ?? .plainText]
        return await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: window) { response in
                continuation.resume(returning: response == .OK ? panel.urls : nil)
            }
        }
    }
}

private extension WorkspaceWindow {
    func respond(to request: WorkspaceRequest) async throws -> String {
        guard let state else { throw WorkspaceStoreError.unsupportedOperation }
        if let revision = request.revision, revision != resetGeneration { throw WorkspaceStoreError.invalidRecord }
        switch request.action {
        case "library":
            refresh.willRead()
            return try await store.libraryJSON()
        case "savePrompt":
            guard request.revision == resetGeneration, let prompt = request.prompt else {
                throw WorkspaceStoreError.invalidRecord
            }
            return try encode(await store.save(prompt, original: request.original))
        case "importPrompts":
            return try encode(await store.importPrompts(request.prompts ?? []))
        case "importArchive":
            guard let text = request.text else { throw WorkspaceStoreError.invalidRecord }
            let service = ImportExportService(dbWriter: state.dbWriter)
            let imported = try await service.importJSON(from: Data(text.utf8), duplicateHandling: .skip)
            return try encode(["folders": imported.folders, "prompts": imported.prompts])
        case "movePrompts":
            try await store.move(request.moves ?? [])
        case "deletePrompt":
            guard let original = request.original else { throw WorkspaceStoreError.invalidRecord }
            try await store.deletePrompt(original)
        case "togglePin":
            guard let id = request.id else { throw WorkspaceStoreError.invalidRecord }
            try await state.promptRepo.toggleFavorite(id: id)
        case "saveFolder":
            return try encode(await store.saveFolder(id: request.id, name: request.text ?? "", parent: request.parent))
        default:
            return try await handleEditor(request, state: state)
        }
        return "null"
    }

    func handleEditor(_ request: WorkspaceRequest, state: AppState) async throws -> String {
        switch request.action {
        case "drafts":
            return try encode(await store.drafts())
        case "keepDraft":
            guard request.revision == resetGeneration,
                  let original = request.original, let prompt = request.prompt else {
                throw WorkspaceStoreError.invalidRecord
            }
            try await store.keepDraft(WorkspaceDraft(original: original, edited: prompt))
        case "discardDraft":
            guard request.revision == resetGeneration, let id = request.id else {
                throw WorkspaceStoreError.invalidRecord
            }
            try await store.discardDraft(id)
        case "presentation", "selection":
            defer { pendingPresentation = nil }
            if request.action == "selection" { return try encode(pendingPresentation?.promptID) }
            return try encode(pendingPresentation)
        case "revision":
            return try encode(resetGeneration)
        case "settings":
            state.settings.currentSettingsPane = SettingsPane(rawValue: request.text ?? "") ?? .general
            showApplicationSettings()
        case "quickSettings":
            return try quickSettings(request, state: state)
        case "manageFolders":
            WindowOpener.openFolderManagement()
        case "shortcut":
            return try encode(ShortcutDisplayProvider().currentLabel)
        default:
            return try await respondToWindowAction(request, state: state)
        }
        return "null"
    }

    func quickSettings(_ request: WorkspaceRequest, state: AppState) throws -> String {
        let settings = state.settings
        if let mode = request.text {
            if mode == "off" {
                settings.notchEnabled = false
                state.notch?.setEnabled(false)
            } else if let activation = NotchActivationMode(rawValue: mode) {
                settings.notchActivationMode = activation
                settings.notchEnabled = true
                state.notch?.setEnabled(true)
                state.notch?.configurationChanged()
            } else { throw WorkspaceStoreError.invalidRecord }
        }
        if let flag = request.flag { settings.dismissAfterCopy = flag == 1 }
        return try encode([
            "notch": settings.notchEnabled ? settings.notchActivationMode.rawValue : "off",
            "notchMotion": settings.notchMotion.preset.title,
            "afterCopy": settings.dismissAfterCopy ? "close" : "keep"
        ])
    }

    func respondToWindowAction(_ request: WorkspaceRequest, state: AppState) async throws -> String {
        switch request.action {
        case "references":
            return try encode(await store.references())
        case "saveReference":
            guard let entry = request.reference else { throw WorkspaceStoreError.invalidRecord }
            try await store.saveReference(entry)
        case "openURL":
            NetworkLink.open(request.text)
        case "copy":
            state.clipboard.copy(request.text ?? "")
            if let id = request.id {
                try? await state.promptRepo.incrementUseCount(id: id)
            }
        case "export":
            return try encode(await exportLibrary(writer: state.dbWriter))
        case "dirty":
            window?.isDocumentEdited = request.flag == 1
        case "language":
            if let raw = request.text {
                guard let value = AppLanguage(rawValue: raw) else { throw WorkspaceStoreError.invalidRecord }
                state.settings.language = value
            }
            return try encode(L10n.snapshot)
        case "appearance":
            if let raw = request.text, let appearance = AppSettings.Appearance(rawValue: raw) {
                state.settings.appearance = appearance
                appearance.apply()
            }
            return try encode(state.settings.appearance.rawValue)
        default:
            throw WorkspaceStoreError.unsupportedOperation
        }
        return "null"
    }

    func encode<T: Encodable>(_ value: T) throws -> String {
        guard let json = String(bytes: try JSONEncoder().encode(value), encoding: .utf8)
        else { throw WorkspaceStoreError.invalidRecord }
        return json
    }

    func exportLibrary(writer: any DatabaseWriter) async throws -> Bool {
        guard let window else { return false }
        let panel = NSSavePanel()
        panel.title = L10n.text("导出提示词和分类", "Export Prompts and Folders")
        panel.prompt = L10n.text("导出", "Export")
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "promptshelf-export.json"
        let url: URL? = await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: window) { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
        if let url {
            let data = try await ImportExportService(dbWriter: writer).exportJSON()
            try await Task.detached { try data.write(to: url, options: .atomic) }.value
            return true
        }
        return false
    }
}

private struct WorkspaceRequest: Decodable {
    let action: String
    let id: String?
    let parent: String?
    let text: String?
    let flag: Int?
    let revision: Int?
    let prompt: WorkspacePrompt?
    let original: WorkspacePrompt?
    let prompts: [WorkspacePrompt]?
    let moves: [WorkspaceMove]?
    let reference: WorkspaceReference?
}
