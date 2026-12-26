import AppKit
import GRDB
import SwiftUI
import XCTest
@testable import Promptly

/// Native rendering smoke checks use temporary visible windows so AppKit publishes
/// accessibility elements. They never activate the app, inject input, request
/// Accessibility permission, or read the user's prompt database.
@MainActor
final class PromptIslandRenderingTests: XCTestCase {
    private var database: DatabaseQueue?
    private var defaults: UserDefaults?
    private var suiteName: String?
    private var windows: [NSWindow] = []

    override func setUp() async throws {
        database = try TestDatabaseHelper.makeTestDatabase()
        let name = "PromptIslandRenderingTests.\(UUID().uuidString)"
        suiteName = name
        defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults?.set(false, forKey: "notchEnabled")
    }

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        windows = []
        if let suiteName { defaults?.removePersistentDomain(forName: suiteName) }
        defaults = nil
        suiteName = nil
        database = nil
    }

    func test_populatedPanelRendersNestedFolderRowsAndSelectedPreview() async throws {
        let database = try XCTUnwrap(database)
        let folderRepo = FolderRepository(dbWriter: database)
        let promptRepo = PromptRepository(dbWriter: database)
        let root = try await folderRepo.create(name: "研究")
        let child = try await folderRepo.create(name: "论文", parentId: root.id)
        let prompt = try await promptRepo.create(
            name: "渲染测试提示词", content: "这是完整的中文正文。\nSecond line stays readable.", folderId: child.id
        )
        try await promptRepo.toggleFavorite(id: prompt.id)
        let model = try makeModel()
        defer { model.cleanup() }
        let host = hostView(LauncherView(viewModel: model), size: NSSize(width: 820, height: 500))

        await waitUntil(host: host) { model.results.contains(where: { $0.id == prompt.id }) }
        await waitUntil(host: host) { self.element("promptRow.\(prompt.id)", in: host) != nil }

        XCTAssertNotNil(element("launcher.searchField", in: host))
        XCTAssertNotNil(element("launcher.newPrompt", in: host))
        XCTAssertNotNil(element("launcher.workspace", in: host))
        XCTAssertNotNil(element("launcher.newFolder", in: host))
        XCTAssertNotNil(element("launcher.manageFolders", in: host))
        XCTAssertNotNil(element("launcher.scope.recent", in: host))
        XCTAssertNotNil(element("launcher.copy", in: host))
        XCTAssertEqual(model.selectedResultId, prompt.id)
        XCTAssertTrue(accessibleText(in: host).contains("论文"))
        XCTAssertTrue(accessibleText(in: host).contains("渲染测试提示词"))
        try assertRendered(host, expectedSize: NSSize(width: 820, height: 500), name: "populated-panel")
    }

    func test_emptyPanelRendersCreateActionWithoutCopyControl() async throws {
        let model = try makeModel(searchAction: { _ in [] })
        defer { model.cleanup() }
        let host = hostView(LauncherView(viewModel: model), size: NSSize(width: 820, height: 500))

        await waitUntil(host: host) {
            self.accessibleText(in: host).contains(L10n.isEnglish ? "No Prompts Yet" : "暂无提示词")
        }

        XCTAssertNotNil(element("launcher.newPrompt", in: host))
        XCTAssertTrue(model.visibleResults.isEmpty)
        XCTAssertNil(element("launcher.copy", in: host))
        XCTAssertTrue(accessibleText(in: host).contains(L10n.isEnglish ? "No Prompts Yet" : "暂无提示词"))
        try assertRendered(host, expectedSize: NSSize(width: 820, height: 500), name: "empty-panel")
    }

    func test_searchFailureRendersRetryInsteadOfACopyAction() async throws {
        enum ExpectedFailure: Error { case unavailable }
        let model = try makeModel(searchAction: { _ in throw ExpectedFailure.unavailable })
        defer { model.cleanup() }
        let host = hostView(LauncherView(viewModel: model), size: NSSize(width: 820, height: 500))

        await waitUntil(host: host) { model.searchError != nil }
        await waitUntil(host: host) { self.accessibleText(in: host).contains(L10n.isEnglish ? "Retry" : "重试") }

        XCTAssertEqual(model.searchError, .failed(.search))
        XCTAssertNil(element("launcher.copy", in: host))
        try assertRendered(host, expectedSize: NSSize(width: 820, height: 500), name: "search-error-panel")
    }

    func test_promptEditorLoadsFixtureIntoEditableControls() async throws {
        let database = try XCTUnwrap(database)
        let prompt = Prompt(name: "编辑标题", content: "待编辑的正文", tags: ["测试"])
        let host = hostView(
            PromptEditorView(
                promptRepo: PromptRepository(dbWriter: database),
                folderRepo: FolderRepository(dbWriter: database),
                observer: DatabaseObserver(dbWriter: database),
                existingPrompt: prompt
            ),
            size: NSSize(width: 560, height: 560)
        )

        await waitUntil(host: host) {
            self.element("promptEditor.nameField", in: host)?.accessibilityValue() as? String == prompt.name
        }

        XCTAssertNotNil(element("promptEditor.contentEditor", in: host))
        XCTAssertEqual(element("promptEditor.saveButton", in: host)?.isAccessibilityEnabled(), true)
        try assertRendered(host, expectedSize: NSSize(width: 560, height: 560), name: "prompt-editor")
    }

    func test_emptyFolderEditorDisablesSaveAndKeepsParentPickerVisible() async throws {
        let database = try XCTUnwrap(database)
        let parent = Folder(name: "父级分类")
        let host = hostView(
            FolderEditorView(
                folderRepo: FolderRepository(dbWriter: database),
                existingFolder: nil,
                availableFolders: [parent]
            ),
            size: NSSize(width: 420, height: 220)
        )

        await waitUntil(host: host) { self.element("folderEditor.saveButton", in: host) != nil }

        XCTAssertNotNil(element("folderEditor.nameField", in: host))
        XCTAssertEqual(element("folderEditor.saveButton", in: host)?.isAccessibilityEnabled(), false)
        XCTAssertTrue(accessibleText(in: host).contains(L10n.isEnglish ? "Parent Folder" : "上级分类"))
        try assertRendered(host, expectedSize: NSSize(width: 420, height: 220), name: "folder-editor")
    }

    private func settingsState(_ settings: AppSettings) throws -> AppState {
        AppState(
            dbWriter: try XCTUnwrap(database),
            settings: settings,
            launcher: RenderingLauncher(),
            hotkeys: RenderingHotkeys()
        )
    }

    func test_generalSettingsRendersIsolatedPreferences() async throws {
        let settings = AppSettings(userDefaults: try XCTUnwrap(defaults))
        let state = try settingsState(settings)
        defer { state.terminate() }
        let host = hostView(
            GeneralSettingsView(settings: settings).environmentObject(state),
            size: NSSize(width: 460, height: 380)
        )

        await waitUntil(host: host) { self.element("settings.appearancePicker", in: host) != nil }

        XCTAssertNotNil(element("settings.language", in: host))
        XCTAssertNotNil(element("settings.notchEnabled", in: host))
        XCTAssertNotNil(element("settings.notchActivationMode", in: host))
        XCTAssertNotNil(element("settings.openNotchMotion", in: host))
        XCTAssertNotNil(element("settings.dismissAfterCopy", in: host))
        XCTAssertFalse(settings.notchEnabled)
        try assertRendered(host, expectedSize: NSSize(width: 460, height: 380), name: "general-settings")
    }

    func test_notchMotionPageRendersBothAppearancesWithNamedControls() async throws {
        let settings = AppSettings(userDefaults: try XCTUnwrap(defaults))
        settings.notchEnabled = true
        for scheme in [ColorScheme.light, .dark] {
            let size = CGSize(width: 520, height: 440)
            let host = hostView(
                NotchMotionSettingsView(settings: settings)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, scheme),
                size: size
            )
            await waitUntil(host: host) { self.element("settings.motion.opening", in: host) != nil }
            for id in ["preset", "opening", "closing", "elasticity", "hover", "reset"] {
                XCTAssertNotNil(element("settings.motion.\(id)", in: host), "Missing \(id)")
            }
            let replay = element("settings.motion.replay", in: host)
            XCTAssertEqual(replay == nil, NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            try assertRendered(host, expectedSize: size, name: "motion-settings-\(scheme)")
        }
    }

    func test_animationTabIsReachableFromNativeSettingsAndReflectsDisabledControls() async throws {
        let settings = AppSettings(userDefaults: try XCTUnwrap(defaults))
        let state = try settingsState(settings)
        defer { state.terminate() }
        let size = CGSize(width: 520, height: 440)
        let window = SettingsView.makeWindow(state: state)
        windows.append(window)
        let host = try XCTUnwrap(window.contentView)
        // AppKit can include the title bar until the first layout pass.
        XCTAssertEqual(host.bounds.width, size.width)
        XCTAssertGreaterThanOrEqual(host.bounds.height, size.height)
        window.orderFront(nil)
        await waitUntil(host: host) { self.element("settings.openNotchMotion", in: host) != nil }
        try assertRendered(host, expectedSize: size, name: "settings-native-general")
        settings.currentSettingsPane = try XCTUnwrap(SettingsPane(rawValue: "notch"))
        await waitUntil(host: host) { self.element("settings.motion.opening", in: host) != nil }
        XCTAssertEqual(element("settings.motion.hover", in: host)?.isAccessibilityEnabled(), false)
        settings.notchEnabled = true
        settings.notchMotion.preset = .off
        await waitUntil(host: host) {
            self.element("settings.motion.elasticity", in: host)?.isAccessibilityEnabled() == false
        }
        XCTAssertEqual(element("settings.motion.hover", in: host)?.isAccessibilityEnabled(), true)
        settings.notchMotion.tune(\.elasticity, value: 68)
        await waitUntil(host: host) {
            self.element("settings.motion.elasticity", in: host)?.isAccessibilityEnabled() == true
        }
        try assertRendered(host, expectedSize: size, name: "settings-native-custom")
    }

    func test_noMatchesOffersClearSearchAndKeepsSearchAccessible() async throws {
        let model = try makeModel(searchAction: { _ in [] })
        model.query = "不存在的内容"
        defer { model.cleanup() }
        let host = hostView(LauncherView(viewModel: model), size: NSSize(width: 820, height: 500))
        await waitUntil(host: host) { self.element("launcher.clearSearch", in: host) != nil }
        XCTAssertNotNil(element("launcher.searchField", in: host))
        XCTAssertNotNil(element("launcher.clearSearch", in: host))
        XCTAssertNil(element("launcher.copy", in: host))
    }

    func test_settingsKeepTransferActionsVisibleAndDetailsCollapsed() async throws {
        let database = try XCTUnwrap(database)
        let host = hostView(DataSettingsView(
            promptRepo: PromptRepository(dbWriter: database), folderRepo: FolderRepository(dbWriter: database)
        ), size: NSSize(width: 520, height: 440))
        await waitUntil(host: host) { self.element("settings.importPrompts", in: host) != nil }
        let actions = [
            "settings.importPrompts", "settings.exportPrompts", "settings.exportBackup", "settings.restoreBackup"
        ]
        for id in actions {
            XCTAssertNotNil(element(id, in: host))
        }
        XCTAssertNotNil(element("settings.storageDetails", in: host))
        XCTAssertNil(element("settings.folderManagement", in: host))
        XCTAssertFalse(accessibleText(in: host).contains("Application Support"))
        try assertRendered(host, expectedSize: NSSize(width: 520, height: 440), name: "data-settings")
    }

    func test_folderManagementRendersHierarchyAndRowActions() async throws {
        let database = try XCTUnwrap(database)
        let repo = FolderRepository(dbWriter: database)
        let parent = try await repo.create(name: "研究")
        let child = try await repo.create(name: "论文", parentId: parent.id)
        let host = hostView(
            FolderManagementView(folderRepo: repo, promptRepo: PromptRepository(dbWriter: database)),
            size: NSSize(width: 460, height: 400)
        )
        await waitUntil(host: host) { self.element("folders.row.\(child.id)", in: host) != nil }
        XCTAssertNotNil(element("folders.row.\(parent.id)", in: host))
        XCTAssertNotNil(element("folders.row.\(child.id)", in: host))
        try assertRendered(host, expectedSize: NSSize(width: 460, height: 400), name: "folder-management")
    }

}

extension PromptIslandRenderingTests {
    func test_switchingNativeSettingsInPlaceUpdatesWindowAndControlsInBothLanguages() async throws {
        let before = L10n.snapshot
        defer { L10n.apply(before.preference, preferred: [before.resolved.rawValue]) }
        let settings = AppSettings(userDefaults: try XCTUnwrap(defaults))
        settings.notchEnabled = true
        settings.language = .english
        let state = try settingsState(settings)
        defer { state.terminate() }
        let window = SettingsView.makeWindow(state: state)
        windows.append(window)
        let content = try XCTUnwrap(window.contentView)
        window.orderFront(nil)
        for language in [AppLanguage.english, .simplifiedChinese] {
            settings.language = language
            let english = language == .english
            await waitUntil(host: content) {
                self.accessibleText(in: content).contains(english ? "Show Notch" : "显示灵动岛入口")
            }
            XCTAssertEqual(window.title, english ? "App Settings" : "App 设置")
            XCTAssertEqual(settings.currentSettingsPane, .general)
            XCTAssertNotNil(element("settings.language", in: content))
            XCTAssertNotNil(element("settings.notchActivationMode", in: content))
            try await Task.sleep(for: .milliseconds(180))
            try assertRendered(content, expectedSize: SettingsView.size, name: english ? "language-en" : "language-zh")
        }
    }

    func test_searchExcerptShowsLateMatchWithReadableContext() {
        let preamble = String(repeating: "输出前检查。", count: 110)
        let body = preamble + "\n\n复查原始 Evidence Chain 以及出处。"
        let excerpt = LauncherResultRow.excerpt(from: body, query: "evidence chain")
        XCTAssertTrue(excerpt.contains("原始 Evidence Chain 以及出处"))
        XCTAssertFalse(excerpt.contains("\n"))
        XCTAssertLessThan(excerpt.count, 180)
        XCTAssertEqual(LauncherResultRow.excerpt(from: "中文内容\n第二行", query: ""), "中文内容 第二行")
    }

    func test_shortcutSettingsHideDiagnosticsUntilRequested() async throws {
        let host = hostView(HotkeySettingsView(),
                            size: NSSize(width: 520, height: 440))
        await waitUntil(host: host) { self.element("settings.shortcutRecorder", in: host) != nil }
        XCTAssertNotNil(element("settings.pastePermissionStatus", in: host))
        XCTAssertNotNil(element("settings.openAccessibility", in: host))
        XCTAssertFalse(accessibleText(in: host).contains(L10n.isEnglish ? "Copy Diagnostics" : "复制诊断信息"))
        try assertRendered(host, expectedSize: NSSize(width: 520, height: 440), name: "shortcut-settings")
    }

    func test_newPromptUsesSelectedFolderContext() async throws {
        let database = try XCTUnwrap(database)
        let folders = FolderRepository(dbWriter: database)
        let parent = try await folders.create(name: "研究")
        let child = try await folders.create(name: "论文", parentId: parent.id)
        let route = PromptEditorRoute.newInFolder(folderId: child.id)
        let decoded = try JSONDecoder().decode(PromptEditorRoute.self, from: JSONEncoder().encode(route))
        XCTAssertEqual(decoded, route)
        let host = hostView(PromptEditorView(
            promptRepo: PromptRepository(dbWriter: database),
            folderRepo: folders,
            observer: DatabaseObserver(dbWriter: database),
            initialFolderId: child.id
        ), size: NSSize(width: 560, height: 560))
        await waitUntil(host: host) {
            let value = self.element("promptEditor.folderPicker", in: host)?.accessibilityValue() as? String ?? ""
            return value.contains("研究") && value.contains("论文")
        }
    }

    func test_glassPanelDarkAppearanceKeepsReadableContentAndActions() async throws {
        let database = try XCTUnwrap(database)
        let prompt = try await PromptRepository(dbWriter: database).create(name: "深色界面", content: "正文仍然清晰可读。")
        let model = try makeModel()
        defer { model.cleanup() }
        let host = hostView(LauncherView(viewModel: model).environment(\.colorScheme, .dark),
                            size: NSSize(width: 820, height: 500))
        host.window?.appearance = NSAppearance(named: .darkAqua)
        await waitUntil(host: host) {
            model.selectedResultId == prompt.id && !model.isSearching && self.element("launcher.copy", in: host) != nil
        }
        XCTAssertNotNil(element("launcher.previewContent", in: host))
        XCTAssertEqual(element("launcher.copy", in: host)?.isAccessibilityEnabled(), true)
        XCTAssertTrue(accessibleText(in: host).contains("正文仍然清晰可读。"))
        try assertRendered(host, expectedSize: NSSize(width: 820, height: 500), name: "glass-panel-dark")
    }

    private func makeModel(searchAction: LauncherViewModel.SearchAction? = nil) throws -> LauncherViewModel {
        let database = try XCTUnwrap(database)
        return LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database),
            settings: AppSettings(userDefaults: try XCTUnwrap(defaults)),
            clipboard: RenderingClipboard(),
            clipboardHistory: ClipboardHistory(maxItems: 0),
            pasteService: RenderingPasteService(),
            searchAction: searchAction
        )
    }

    private func hostView<Content: View>(_ view: Content, size: NSSize) -> NSHostingView<Content> {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        windows.append(window)
        window.center()
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(window.isVisible, "AppKit accessibility requires a visible test host")
        return host
    }

    private func assertRendered(
        _ host: NSView,
        expectedSize: NSSize,
        name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.bounds.width, expectedSize.width, accuracy: 1, file: file, line: line)
        XCTAssertEqual(host.bounds.height, expectedSize.height, accuracy: 1, file: file, line: line)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds), file: file, line: line)
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]), file: file, line: line)
        XCTAssertGreaterThan(data.count, 1_000, "Expected rendered content, not an empty image", file: file, line: line)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(host.window?.isVisible ?? false, file: file, line: line)
    }

    private func element(_ identifier: String, in host: NSView) -> RenderedAccessibilityElement? {
        accessibilityElements(in: host).first { $0.accessibilityIdentifier() == identifier }
    }

    private func accessibleText(in host: NSView) -> String {
        accessibilityElements(in: host)
            .flatMap { node in
                [
                    node.accessibilityLabel(),
                    node.accessibilityTitle(),
                    node.accessibilityValue() as? String
                ].compactMap { $0 }
            }
            .joined(separator: "\n")
    }

    private func accessibilityElements(in host: NSView) -> [RenderedAccessibilityElement] {
        var result: [RenderedAccessibilityElement] = []
        var visited = Set<ObjectIdentifier>()
        func visit(_ object: Any) {
            // SwiftUI AccessibilityNode implements the informal getters without
            // declaring conformance to the full NSAccessibilityProtocol.
            guard let object = object as? NSObject,
                  visited.insert(ObjectIdentifier(object)).inserted else { return }
            let node = RenderedAccessibilityElement(object: object)
            result.append(node)
            for child in node.children { visit(child) }
        }
        visit(host)
        return result
    }

    private func waitUntil(host: NSView, condition: @escaping @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            host.layoutSubtreeIfNeeded()
            if condition() { return }
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
        }
        XCTFail("Hosted view did not reach expected content: \(accessibleText(in: host))")
    }
}

/// In-process AX inspection, not AXUIElement access to another application's process.
@MainActor
private struct RenderedAccessibilityElement {
    let object: NSObject

    var children: [Any] { value("accessibilityChildren") as? [Any] ?? [] }
    func accessibilityIdentifier() -> String? { value("accessibilityIdentifier") as? String }
    func accessibilityLabel() -> String? { value("accessibilityLabel") as? String }
    func accessibilityTitle() -> String? { value("accessibilityTitle") as? String }
    func accessibilityValue() -> Any? { value("accessibilityValue") }
    // Missing AX properties must stay distinguishable from a disabled control.
    // swiftlint:disable:next discouraged_optional_boolean
    func isAccessibilityEnabled() -> Bool? {
        value("accessibilityEnabled", getter: "isAccessibilityEnabled") as? Bool
    }

    private func value(_ key: String, getter: String? = nil) -> Any? {
        guard object.responds(to: NSSelectorFromString(getter ?? key)) else { return nil }
        return object.value(forKey: key)
    }
}

@MainActor
private final class RenderingClipboard: ClipboardProviding {
    func copy(_ text: String) { XCTFail("Rendering must not copy to the clipboard") }
    func currentString() -> String? { nil }
}

@MainActor
private final class RenderingPasteService: PasteServicing {
    func copyAndPaste(_ text: String, beforePaste: @escaping () -> Void, completion: @escaping (PasteOutcome) -> Void) {
        XCTFail("Rendering must not inject a paste")
    }
}

@MainActor
private final class RenderingHotkeys: HotkeyManaging {
    var onOpenLauncher: (() -> Void)?
    func start() {}
    func stop() {}
}

@MainActor
private final class RenderingLauncher: LauncherCoordinating {
    func configure(searchEngine: SearchEngine, promptRepo: PromptRepository, settings: AppSettings) {}
    func toggle() {}
    func show() {}
    func hide() {}
    func cleanup() {}
}
