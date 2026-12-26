import AppKit
import GRDB
import SwiftUI
import XCTest
@testable import Promptly

@MainActor
final class NotchShelfRenderingTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        windows = []
    }

    func test_compactShelfKeepsSearchSelectionAndCopyWithinItsBounds() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let prompt = try await PromptRepository(dbWriter: database).create(name: "中文润色", content: "保留原意。")
        let model = makeModel(database: database)
        defer { model.cleanup() }
        let host = hostView(NotchShelfView(viewModel: model, focusSearch: false, onOpenLibrary: {}, onClose: {}))

        await waitUntil(host: host) {
            !model.isSearching && self.element("notch.result.\(prompt.id)", in: host) != nil
        }

        let controls = [
            "notch.search", "notch.openLibrary", "notch.workspace", "notch.notes", "notch.close", "notch.copy"
        ]
        for identifier in controls {
            XCTAssertNotNil(element(identifier, in: host))
        }
        XCTAssertEqual(model.selectedResultId, prompt.id)
        XCTAssertEqual(host.bounds.size, NSSize(width: 440, height: 280))
        XCTAssertEqual(element("notch.copy", in: host)?.value("accessibilityEnabled", getter: "isAccessibilityEnabled")
            as? Bool, true)
        try attach(host, name: "compact-notch-shelf")
    }

    func test_liveNotchLanguageSwitchAndLocalizedStarterScreens() async throws {
        let prior = L10n.snapshot
        defer { L10n.apply(prior.preference, preferred: [prior.resolved.rawValue]) }
        for language in [AppLanguage.english, .simplifiedChinese] {
            try await verifyLocalizedShelf(language)
        }
    }

    private func verifyLocalizedShelf(_ language: AppLanguage) async throws {
        let suite = "LocalizedShelf.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(userDefaults: defaults)
        settings.language = language
        let database = try TestDatabaseHelper.makeTestDatabase()
        let example = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(language == .english ? "examples/Starter.en.json" : "examples/Starter.json")
        _ = try await ImportExportService(dbWriter: database).importJSON(from: Data(contentsOf: example))
        let model = makeModel(database: database)
        let presenter = NotchShelfPresenter(viewModel: model, settings: settings, reduceMotion: { true })
        defer { presenter.hide(); model.cleanup() }
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        presenter.show(onActivate: {})
        let panel = try XCTUnwrap(NSApp.windows.compactMap { $0 as? NotchShelfWindow }
            .first { !before.contains(ObjectIdentifier($0)) })
        let host = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try XCTUnwrap(host.onHover)
        host.onHover = nil
        hover(true)
        await waitUntil(host: host) { self.element("notch.copy", in: host) != nil && !model.isSearching }
        XCTAssertEqual(model.visibleResults.count, 6)
        let selected = try XCTUnwrap(model.selectedResultId)
        // Transparent glass needs a deterministic backdrop on light and dark README pages.
        let backdrop = NSHostingView(rootView: Color(red: 0.13, green: 0.25, blue: 0.30))
        backdrop.sizingOptions = []
        backdrop.frame = host.bounds
        host.addSubview(backdrop, positioned: .below, relativeTo: nil)
        defer { backdrop.removeFromSuperview() }
        try await Task.sleep(for: .milliseconds(165))
        try attach(host, name: language == .english ? "notch-en" : "notch-zh")
        let next: AppLanguage = language == .english ? .simplifiedChinese : .english
        settings.language = next
        await waitUntil(host: host) {
            let search = self.element("notch.search", in: host)?.value("accessibilityLabel") as? String
            return search == (next == .english ? "Search prompts" : "搜索提示词")
        }
        XCTAssertEqual(model.selectedResultId, selected)
        XCTAssertEqual(panel.frame.width, 440)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func test_topicsAndBothLibrariesFitWithoutCoveringTheFifthCopyTarget() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        try await database.write { db in
            var first = Folder(id: "common", name: "常用指令")
            var second = Folder(id: "projects", name: "项目工作流")
            try first.insert(db)
            try second.insert(db)
            let children = ["目标与规划", "判断与决策", "方法与协作", "推进与复盘", "科研验证", "表达与交付"]
            for (offset, name) in children.enumerated() {
                var child = Folder(id: "child-\(offset)", name: name, parentId: "common", sortOrder: offset)
                try child.insert(db)
            }
            var homework = Folder(id: "study", name: "作业帮", parentId: "projects")
            try homework.insert(db)
            try Self.seedCards(db)
        }
        let model = makeModel(database: database)
        defer { model.cleanup() }
        let host = hostView(NotchShelfView(viewModel: model, focusSearch: false, onOpenLibrary: {}, onClose: {}))
        await waitUntil(host: host) {
            !model.isSearching && self.element("notch.result.card-4.copy", in: host) != nil
        }
        for identifier in ["notch.root.common", "notch.root.projects", "notch.root.all",
                           "notch.topic.child-5", "notch.scope.pinned", "notch.scope.recent", "notch.copy"] {
            XCTAssertNotNil(element(identifier, in: host), identifier)
        }
        XCTAssertEqual(model.visibleResults.count, 6)
        XCTAssertEqual(model.selectedResultId, "card-0")
        XCTAssertEqual(host.bounds.size, NSSize(width: 440, height: 280))
        try attach(host, name: "island-common")
        model.selectNotchRoot("projects")
        await waitUntil(host: host) { self.element("notch.result.lesson", in: host) != nil }
        XCTAssertNotNil(element("notch.topic.study", in: host))
        XCTAssertEqual(model.selectedResultId, "lesson")
        XCTAssertNil(element("notch.result.card-0", in: host))
        try attach(host, name: "island-projects")
    }

    nonisolated private static func seedCards(_ db: Database) throws {
        let titles = ["用自己的话复述我的目标", "判断方案是否可行", "接手前先确认计划", "复盘进展并明确下一步",
                      "提炼讨论中的核心问题", "比较两种解释"]
        for (index, name) in titles.enumerated() {
            var card = Prompt(
                id: "card-\(index)",
                name: name,
                content: "示例",
                folderId: "child-0",
                tags: index == 4 ? ["U1", "英文"] : [],
                isFavorite: index < 3,
                pinOrder: index < 3 ? index : nil,
                updatedAt: Date(timeIntervalSince1970: Double(20 - index))
            )
            try card.insert(db)
        }
        var lesson = Prompt(id: "lesson", name: "作业复核", content: "检查要求", folderId: "study")
        try lesson.insert(db)
    }

    func test_failedSearchHasRetryAndCannotOfferStaleCopy() async throws {
        enum ExpectedFailure: Error { case unavailable }
        let database = try TestDatabaseHelper.makeTestDatabase()
        let model = makeModel(database: database, search: { _ in throw ExpectedFailure.unavailable })
        defer { model.cleanup() }
        let host = hostView(NotchShelfView(viewModel: model, focusSearch: false, onOpenLibrary: {}, onClose: {}))

        await waitUntil(host: host) { self.element("notch.retrySearch", in: host) != nil }

        XCTAssertNotNil(element("notch.search", in: host))
        XCTAssertNil(element("notch.copy", in: host))
        XCTAssertNotNil(model.searchError)
    }

    func test_emptyLibraryOffersLibraryActionWithoutCopy() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let model = makeModel(database: database)
        defer { model.cleanup() }
        let host = hostView(NotchShelfView(viewModel: model, focusSearch: false, onOpenLibrary: {}, onClose: {}))

        await waitUntil(host: host) { self.element("notch.emptyLibrary", in: host) != nil }

        XCTAssertNotNil(element("notch.openLibrary", in: host))
        XCTAssertNotNil(element("notch.workspace", in: host))
        XCTAssertNotNil(element("notch.notes", in: host))
        XCTAssertNil(element("notch.copy", in: host))
    }

    func test_notesRequestCanReachWebWorkspaceWithoutAnExistingSelection() throws {
        let encoder = JSONEncoder()
        let noSelection = WorkspacePresentation(mode: .notes, promptID: nil)
        let data = try encoder.encode(noSelection)
        let route = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(route, ["mode": "notes"])

        let selected = WorkspacePresentation(mode: .notes, promptID: "文档 1")
        let selectedData = try encoder.encode(selected)
        let selectedRoute = try XCTUnwrap(JSONSerialization.jsonObject(with: selectedData) as? [String: String])
        XCTAssertEqual(selectedRoute, ["mode": "notes", "promptID": "文档 1"])
    }

    private func makeModel(
        database: DatabaseQueue, search: LauncherViewModel.SearchAction? = nil
    ) -> LauncherViewModel {
        LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database),
            clipboard: ShelfRenderingClipboard(),
            clipboardHistory: ClipboardHistory(maxItems: 0),
            searchAction: search
        )
    }

    private func hostView<Content: View>(_ view: Content) -> NSHostingView<Content> {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 280),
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
        return host
    }

    private func element(_ identifier: String, in host: NSView) -> ShelfAccessibilityElement? {
        var visited = Set<ObjectIdentifier>()
        func find(_ object: Any) -> ShelfAccessibilityElement? {
            guard let object = object as? NSObject,
                  visited.insert(ObjectIdentifier(object)).inserted else { return nil }
            let node = ShelfAccessibilityElement(object: object)
            if node.value("accessibilityIdentifier") as? String == identifier { return node }
            for child in node.value("accessibilityChildren") as? [Any] ?? [] {
                if let found = find(child) { return found }
            }
            return nil
        }
        return find(host)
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
        XCTFail("Compact shelf did not reach expected content")
    }

    private func attach(_ host: NSView, name: String) throws {
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
private struct ShelfAccessibilityElement {
    let object: NSObject

    func value(_ key: String, getter: String? = nil) -> Any? {
        guard object.responds(to: NSSelectorFromString(getter ?? key)) else { return nil }
        return object.value(forKey: key)
    }
}

@MainActor
private final class ShelfRenderingClipboard: ClipboardProviding {
    func copy(_ text: String) { XCTFail("Rendering must not alter the clipboard") }
    func currentString() -> String? { nil }
}
