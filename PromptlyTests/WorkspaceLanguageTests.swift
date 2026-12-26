import AppKit
import GRDB
import WebKit
import XCTest
@testable import Promptly

/// Exercise the shipping HTML and native message handler in a separate WebKit
/// data store. None of these windows can load the user's library or Web storage.
@MainActor
final class WorkspaceLanguageTests: XCTestCase {
    private let suite = "WorkspaceLanguageTests.\(UUID().uuidString)"
    private var previous: LanguageSnapshot?
    private var state: AppState?
    private var workspace: WorkspaceWindow?
    private var window: NSWindow?
    private var page: WKWebView?

    override func setUp() async throws {
        previous = L10n.snapshot
    }

    override func tearDown() async throws {
        page?.configuration.userContentController.removeScriptMessageHandler(forName: "workspace", contentWorld: .page)
        page?.stopLoading()
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        state?.terminate()
        state = nil
        workspace = nil
        page = nil
        window = nil
        UserDefaults.standard.removePersistentDomain(forName: suite)
        if let previous { L10n.apply(previous.preference, preferred: [previous.resolved.rawValue]) }
    }

    private func starter(_ choice: AppLanguage) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("examples/\(choice == .english ? "Starter.en.json" : "Starter.json")")
        return try Data(contentsOf: url)
    }

    func test_bothStarterFilesCoexistWithoutCollisionsAndRepeatedImportsSkipDuplicates() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let service = ImportExportService(dbWriter: database)
        for choice in [AppLanguage.english, .simplifiedChinese] {
            let data = try starter(choice)
            let first = try await service.importJSON(from: data)
            XCTAssertEqual(first.prompts, 12)
            XCTAssertEqual(first.folders, 8)
            let second = try await service.importJSON(from: data)
            XCTAssertEqual(second.prompts, 0)
            XCTAssertEqual(second.folders, 0)
        }
        let library = try await WorkspaceStore(writer: database).library()
        XCTAssertEqual(library.prompts.count, 24)
        XCTAssertEqual(library.folders.count, 16)
        XCTAssertEqual(library.prompts.filter { $0.tags.contains("U3") && $0.body.contains("{{Prompt}}") }.count, 2)
    }

    private func open(_ language: AppLanguage) async throws -> WKWebView {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let settings = AppSettings(userDefaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        settings.language = language
        let owner = AppState(dbWriter: database, settings: settings, launcher: TestLauncher(), hotkeys: NoHotkeys())
        state = owner
        _ = try await ImportExportService(dbWriter: database).importJSON(from: starter(language))
        let workspace = WorkspaceWindow(state: owner, websiteDataStore: .nonPersistent())
        self.workspace = workspace
        let window = try XCTUnwrap(workspace.windowForPresentation())
        self.window = window
        window.setContentSize(CGSize(width: 1240, height: 790))
        let web = try XCTUnwrap(window.contentView as? WKWebView)
        self.page = web
        window.center()
        window.orderFront(nil)
        try await ready("document.querySelector('.list-count')?.textContent === '12'")
        try await ready("!!document.querySelector('.body-input')")
        return web
    }

    func test_nativeSwitchKeepsCurrentEditorAndDocumentAndWebSwitchPersists() async throws {
        let web = try await open(.simplifiedChinese)
        let owner = try XCTUnwrap(state)
        let before = try await WorkspaceStore(writer: owner.dbWriter).library()
        try await ready("document.documentElement.lang === 'zh-Hans' && document.title.includes('工作台')")
        _ = try await web.evaluateJavaScript("""
        window.editorBeforeSwitch = document.querySelector('.body-input')
        window.editorBeforeSwitch.focus()
        window.editorBeforeSwitch.setSelectionRange(3, 8)
        """)
        owner.settings.language = .english
        try await ready("document.documentElement.lang === 'en' && document.body.innerText.includes('Settings')")
        let survived = try await web.evaluateJavaScript("""
        editorBeforeSwitch === document.querySelector('.body-input') && editorBeforeSwitch.selectionStart === 3
          && editorBeforeSwitch.selectionEnd === 8 && editorBeforeSwitch.value.includes('复述')
        """)
        XCTAssertEqual(survived as? Bool, true)
        let request = """
        return JSON.parse(await window.webkit.messageHandlers.workspace.postMessage(
          JSON.stringify({action: 'language', text: 'zh-Hans'})
        )).resolved
        """
        let result = try await web.callAsyncJavaScript(request, contentWorld: .page)
        XCTAssertEqual(result as? String, "zh-Hans")
        try await ready("document.title.includes('工作台') && document.body.innerText.includes('设置')")
        XCTAssertEqual(owner.settings.language, .simplifiedChinese)
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(AppSettings(userDefaults: store).language, .simplifiedChinese)
        let after = try await WorkspaceStore(writer: owner.dbWriter).library()
        XCTAssertEqual(after.prompts, before.prompts)
        XCTAssertEqual(after.folders.map(\.name), before.folders.map(\.name))
    }

    func test_englishWorkbenchAtDesktopAndNarrowWidths() async throws {
        try await verifyWorkbench(.english)
    }

    func test_workbenchPickerUpdatesBothSettingsAndRejectsUnknownLanguage() async throws {
        let web = try await open(.english)
        let owner = try XCTUnwrap(state)
        _ = try await web.evaluateJavaScript("document.querySelector('.nav-bottom button:last-child').click()")
        try await ready("!!document.querySelector('.language-row button')")
        _ = try await web.evaluateJavaScript("""
        document.querySelector('.language-row button').dispatchEvent(
          new KeyboardEvent('keydown', {key: 'Enter', bubbles: true, cancelable: true}))
        """)
        try await ready("Array.from(document.querySelectorAll('[role=option]')).some(e=>e.textContent==='简体中文')")
        _ = try await web.evaluateJavaScript("""
        Array.from(document.querySelectorAll('[role=option]')).find(e=>e.textContent==='简体中文')
          .dispatchEvent(new KeyboardEvent('keydown', {key: 'Enter', bubbles: true, cancelable: true}))
        """)
        try await ready("document.documentElement.lang==='zh-Hans' && document.body.innerText.includes('界面语言')")
        XCTAssertEqual(owner.settings.language, .simplifiedChinese)
        let rejected = try await web.callAsyncJavaScript("""
        try {
          await window.webkit.messageHandlers.workspace.postMessage(
            JSON.stringify({action:'language', text:'invalid-language'}))
          return false
        } catch { return true }
        """, contentWorld: .page)
        XCTAssertEqual(rejected as? Bool, true)
        XCTAssertEqual(owner.settings.language, .simplifiedChinese)
        owner.settings.language = .english
        try await ready("document.querySelector('.language-row button')?.textContent.includes('English')")
        try await ready("document.querySelector('.preference-page')?.innerText.includes('Soft')")
    }

    func test_chineseWorkbenchAtDesktopAndNarrowWidths() async throws {
        try await verifyWorkbench(.simplifiedChinese)
    }

    private func verifyWorkbench(_ locale: AppLanguage) async throws {
        let web = try await open(locale)
        let name = locale == .english ? "en" : "zh"
        try await ready("document.documentElement.lang === '\(locale.rawValue)'")
        try await assertContained()
        let header = try await web.evaluateJavaScript("""
        Array.from(document.querySelectorAll('.scope-title h1, .folder-nav-row .nav-button .truncate'))
          .filter(node=>node.scrollWidth > node.clientWidth + 2).map(node=>node.textContent)
        """)
        XCTAssertEqual(header as? [String], [])
        try await capture("editor-\(name)")
        _ = try await web.evaluateJavaScript("document.querySelector('.library-switch button:last-child').click()")
        try await ready("!!document.querySelector('.notes-pane .note-body')")
        try await assertContained()
        try await capture("browse-\(name)")
        for width in [1121, 1120, 1071, 1041, 1040, 921, 920, 821, 820, 740, 700, 680, 1240] {
            window?.setContentSize(CGSize(width: width, height: 790))
            try await ready("window.innerWidth === \(width)")
            try await Task.sleep(for: .milliseconds(70))
            try await assertContained()
            if width == 680 {
                let right = try await web.evaluateJavaScript(
                    "window.innerWidth - document.querySelector('.top-actions').getBoundingClientRect().right"
                )
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(right as? Double), 7)
                try await capture("narrow-browse-\(name)")
            }
        }
        _ = try await web.evaluateJavaScript("document.querySelector('.nav-bottom button:last-child').click()")
        try await ready("!!document.querySelector('.preference-page kbd') && !!document.querySelector('.language-row')")
        let label = try await web.evaluateJavaScript("document.querySelector('.language-row button').textContent")
        XCTAssertEqual((label as? String)?.contains(locale.title), true)
        try await ready("document.querySelectorAll('.preference-page kbd').length === 2")
        try await assertContained()
        try await capture("preferences-\(name)")
        window?.setContentSize(CGSize(width: 680, height: 520))
        try await ready("document.documentElement.clientWidth <= 680")
        try await assertContained()
        try await capture("narrow-settings-\(name)")
    }

    private func assertContained() async throws {
        let page = try XCTUnwrap(page)
        let clipped = try await page.evaluateJavaScript("""
        Array.from(document.querySelectorAll('.topbar,.top-actions,.preference-row,.editor-toolbar,.workspace'))
          .filter(node=>node.scrollWidth > node.clientWidth + 3)
          .map(node=>node.className+': '+node.scrollWidth+' / '+node.clientWidth)
        """)
        XCTAssertEqual(clipped as? [String], [])
    }

    private func ready(_ expression: String) async throws {
        let web = try XCTUnwrap(page)
        let end = ContinuousClock.now + .seconds(9)
        while ContinuousClock.now < end {
            if !web.isLoading, let result = try? await web.evaluateJavaScript("Boolean(\(expression))"),
               result as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(40))
        }
        let summary = try? await web.evaluateJavaScript("document.body.innerText.slice(0,150)")
        XCTFail("Expected \(expression) in isolated workspace: \(summary ?? "-")")
        throw WorkspaceStoreError.invalidRecord
    }

    private func capture(_ name: String) async throws {
        let web = try XCTUnwrap(page)
        try await Task.sleep(for: .milliseconds(230))
        let image = try await web.takeSnapshot(configuration: nil)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let data = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.91]))
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.jpeg")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
private final class TestLauncher: LauncherCoordinating {
    func configure(searchEngine: SearchEngine, promptRepo: PromptRepository, settings: AppSettings) {}
    func toggle() {}
    func show() {}
    func hide() {}
    func cleanup() {}
}

@MainActor
private final class NoHotkeys: HotkeyManaging {
    var onOpenLauncher: (() -> Void)?
    func start() {}
    func stop() {}
}
