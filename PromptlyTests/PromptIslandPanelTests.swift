import AppKit
import GRDB
import SwiftUI
import XCTest
@testable import Promptly

@MainActor
final class PromptIslandPanelTests: XCTestCase {
    func test_launcherUsesExplicitDismissalInsteadOfSystemDeactivationHiding() {
        let panel = LauncherWindow(rootView: AnyView(EmptyView()))
        defer { panel.close() }

        XCTAssertFalse(panel.hidesOnDeactivate)
    }

    func test_filtersIntersectAndKeyboardNavigationUsesVisibleRows() throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database)
        )
        let outside = Prompt(name: "Outside", content: "Other", folderId: "other")
        let first = Prompt(name: "First", content: "One", folderId: "child", isFavorite: true)
        let second = Prompt(name: "Second", content: "Two", folderId: "child")
        model.results = [outside, first, second].map { SearchResult(prompt: $0, rank: 0, folderPath: nil) }
        model.folderFilter = ["child"]
        model.filterChanged()
        XCTAssertEqual(model.visibleResults.map(\.id), [first.id, second.id])
        XCTAssertEqual(model.selectedResultId, first.id)
        model.moveSelectionDown()
        XCTAssertEqual(model.selectedResultId, second.id)
        model.scope = .pinned
        model.filterChanged()
        XCTAssertEqual(model.visibleResults.map(\.id), [first.id])
        XCTAssertEqual(model.selectedResultId, first.id)
        model.cleanup()
    }

    func test_recentScopeUsesLastUseInsteadOfPinOrModificationOrder() throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database)
        )
        let unused = Prompt(name: "Unused", content: "Never copied", isFavorite: true)
        let older = Prompt(name: "Earlier", content: "Copied first", lastUsedAt: Date(timeIntervalSince1970: 10))
        let newer = Prompt(name: "Later", content: "Copied last", lastUsedAt: Date(timeIntervalSince1970: 20))
        model.results = [unused, older, newer].map { SearchResult(prompt: $0, rank: 0, folderPath: nil) }
        model.selectedResultId = older.id
        model.scope = .recent
        model.filterChanged()

        XCTAssertEqual(model.visibleResults.map(\.id), [newer.id, older.id])
        XCTAssertEqual(model.selectedResultId, older.id)
        model.moveSelectionUp()
        XCTAssertEqual(model.selectedResultId, newer.id)
    }

    func test_quickLookupContextReplacesOldFolderAndPreservesSelectedMatch() async throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let match = Prompt(name: "Copied prompt", content: "Known", lastUsedAt: Date())
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database),
            searchAction: { query in query == "Copied" ? [SearchResult(prompt: match, rank: 0, folderPath: nil)] : [] }
        )
        model.selectedFolderId = "stale-folder"
        model.folderFilter = ["stale-folder"]
        model.applyLookupContext(PromptLookupContext(query: "Copied", scope: .recent, selection: match.id))
        defer { model.cleanup() }
        model.search()

        let deadline = ContinuousClock.now + .seconds(2)
        while model.isSearching, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(model.isSearching)
        XCTAssertNil(model.selectedFolderId)
        XCTAssertNil(model.folderFilter)
        XCTAssertEqual(model.visibleResults.map(\.id), [match.id])
        XCTAssertEqual(model.selectedResultId, match.id)
    }

    func test_imeCandidateArrowIsNotInterceptedByLauncher() throws {
        let panel = LauncherWindow(rootView: AnyView(EmptyView()))
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        panel.contentView = editor
        panel.makeFirstResponder(editor)
        editor.setMarkedText(
            "zhong",
            selectedRange: NSRange(location: 5, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        var intercepted = false
        panel.onArrowDown = { intercepted = true }
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: panel.windowNumber,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: 125
        ))
        _ = panel.performKeyEquivalent(with: event)
        XCTAssertFalse(intercepted)
        editor.unmarkText()
        _ = panel.performKeyEquivalent(with: event)
        XCTAssertTrue(intercepted)
    }

    func test_pendingSearchCannotCopyStaleSelection() throws {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let pasteboard = NSPasteboard(name: .init("PromptIslandTests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let clipboard = ClipboardManager(pasteboard: pasteboard)
        clipboard.copy("original clipboard")
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database),
            clipboard: clipboard,
            searchAction: { _ in [] }
        )
        let old = Prompt(name: "Unrelated", content: "wrong prompt")
        model.results = [SearchResult(prompt: old, rank: 0, folderPath: nil)]
        model.selectedResultId = old.id
        model.query = "new query"
        model.search()
        model.copySelected()
        XCTAssertEqual(clipboard.currentString(), "original clipboard")
        model.cleanup()
    }

    func test_sharedDatabaseIsIsolatedDuringTests() throws {
        let path = try DatabaseManager.shared.dbWriter.read { db in
            try String.fetchOne(db, sql: "SELECT file FROM pragma_database_list WHERE name = 'main'")
        }
        XCTAssertTrue(try XCTUnwrap(path).contains("PromptIslandUnitHost-"))
        XCTAssertFalse(try XCTUnwrap(path).contains("Application Support/PromptShelf/"))
    }

    func test_notchSettingSurvivesRestart() throws {
        let suite = "PromptIslandPanelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = AppSettings(userDefaults: defaults)
        XCTAssertTrue(initial.notchEnabled)
        initial.notchEnabled = false
        XCTAssertFalse(AppSettings(userDefaults: defaults).notchEnabled)
    }
}
