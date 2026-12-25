import Foundation
import GRDB
import XCTest
@testable import Promptly

@MainActor
final class NativeRetrievalRegressionTests: XCTestCase {
    func test_sameIDReplacementInvalidatesBothBodyAndRecentlyUsedOrder() throws {
        let model = try makeModel()
        defer { model.cleanup() }
        var first = Prompt(id: "a", name: "First", content: "Old", lastUsedAt: Date(timeIntervalSince1970: 1))
        let second = Prompt(id: "b", name: "Second", content: "B", lastUsedAt: Date(timeIntervalSince1970: 2))
        model.results = [hit(first), hit(second)]
        model.selectedResultId = first.id
        model.scope = .recent
        XCTAssertEqual(model.selectedIndex, 1)
        XCTAssertEqual(model.selectedResult?.prompt.content, "Old")
        model.scope = .pinned
        XCTAssertNil(model.selectedResult)
        XCTAssertTrue(model.visibleResults.isEmpty)
        first.lastUsedAt = Date(timeIntervalSince1970: 3)
        first.content = "New"
        first.isFavorite = true
        model.results[0] = hit(first)
        XCTAssertEqual(model.visibleResults.map(\.id), ["a"])
        XCTAssertEqual(model.selectedResult?.prompt.content, "New")
        model.scope = .recent
        XCTAssertEqual(model.selectedIndex, 0)
        XCTAssertEqual(model.visibleResults.map(\.id), ["a", "b"])
        model.libraryUnavailable = true
        XCTAssertNil(model.selectedResult)
        XCTAssertTrue(model.visibleResults.isEmpty)
        model.libraryUnavailable = false
        XCTAssertEqual(model.selectedResult?.id, "a")
    }

    func test_folderRetargetAndMetadataChangesNeverLeakAnOldTopic() throws {
        let model = try makeModel()
        defer { model.cleanup() }
        var prompt = Prompt(id: "item", name: "原始", content: "正文", folderId: "sub", tags: ["科研与判别"])
        var child = Folder(id: "sub", name: "子类", parentId: "work")
        let root = Folder(id: "work", name: "项目工作流")
        let common = Folder(id: "base", name: "常用指令")
        model.results = [hit(prompt)]
        model.refreshNotchFolders([root, child, common])
        XCTAssertTrue(model.visibleResults.isEmpty)
        model.selectNotchRoot(root.id)
        model.selectNotchTopic("tag:科研与判别")
        XCTAssertEqual(model.selectedResult?.id, "item")
        child.parentId = common.id
        model.refreshNotchFolders([root, child, common])
        XCTAssertNil(model.selectedResult)
        XCTAssertTrue(model.visibleResults.isEmpty)
        child.parentId = root.id
        model.refreshNotchFolders([root, child, common])
        XCTAssertEqual(model.selectedResult?.id, "item")
        prompt.tags = ["启动与澄清"]
        model.results = [hit(prompt)]
        XCTAssertTrue(model.visibleResults.isEmpty)
        model.selectNotchTopic("tag:启动与澄清")
        XCTAssertEqual(model.selectedResult?.id, "item")
        model.folderFilter = [common.id]
        XCTAssertNil(model.selectedResult)
        model.folderFilter = [child.id]
        XCTAssertEqual(model.selectedResult?.id, "item")
        model.dismiss()
        XCTAssertTrue(model.visibleResults.isEmpty)
    }

    func test_queryPriorityAndSelectionFollowNewResultsInsteadOfPreviousPositions() throws {
        let model = try makeModel()
        defer { model.cleanup() }
        let a = Prompt(id: "a", name: "U3 标题", content: "U3")
        let b = Prompt(id: "b", name: "英文", content: "U3", tags: ["U3"])
        let c = Prompt(id: "c", name: "内容", content: "U3")
        model.results = [hit(c), hit(a), hit(b)]
        model.refreshNotchFolders([])
        model.query = "u3"
        XCTAssertEqual(model.visibleResults.map(\.id), ["b", "a", "c"])
        model.selectedResultId = "a"
        XCTAssertEqual(model.selectedIndex, 1)
        model.moveSelectionDown()
        XCTAssertEqual(model.selectedResult?.id, "c")
        model.query = ""
        XCTAssertEqual(model.selectedIndex, 0)
        XCTAssertEqual(model.selectedResult?.id, "c")
        model.results = [hit(a), hit(c)]
        model.moveSelectionUp()
        XCTAssertEqual(model.selectedResult?.id, "a")
        model.selectedResultId = "removed"
        XCTAssertNil(model.selectedResult)
        model.filterChanged()
        XCTAssertEqual(model.selectedResult?.id, "a")
    }

    func test_openWithoutTypingDoesNotDebounceAndTypedSearchStillDoes() async throws {
        let sleep = RecordedDelays()
        let db = try TestDatabaseHelper.makeTestDatabase()
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: db),
            promptRepo: PromptRepository(dbWriter: db),
            sleep: { duration in await sleep.record(duration) },
            searchAction: { _ in [] }
        )
        defer { model.cleanup() }
        model.loadInitialResults()
        await waitUntilReady(model)
        let initial = await sleep.delays
        XCTAssertTrue(initial.isEmpty)
        model.searchNotch("research")
        await waitUntilReady(model)
        let typed = await sleep.delays
        XCTAssertEqual(typed, [50_000_000])
    }

    func test_literalFallbackIncludesEscapedTagsAndNoUnexpectedDelimiterHits() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        try await db.write { db in
            let tags = [#"["prefix\u6a21\u578b\u8fa8\u6790"]"#, #"["中A_b文","研究%材料"]"#, "not JSON", #"["A","B"]"#]
            for (index, tag) in tags.enumerated() {
                var row = Prompt(id: "r\(index)", name: "N", content: "Body")
                row.tagsJSON = tag
                try row.insert(db)
            }
        }
        let search = SearchEngine(dbWriter: db)
        let cases: [(String, [String])] = [
            ("型辨", ["r0"]), ("a_B", ["r1"]), ("究%材", ["r1"]), ("%", ["r1"]), ("_", ["r1"]), ("\",\"", [])
        ]
        for (query, expected) in cases {
            let matches = try await search.search(query: query, limit: Int.max)
            XCTAssertEqual(matches.map(\.id), expected, query)
        }
    }

    func test_longBodyAndFirstRankRemainSearchableAtTheTail() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let repo = PromptRepository(dbWriter: db)
        let direct = try await repo.create(name: "材料研究", content: "精确")
        let suffix = try await repo.create(name: "正文", content: String(repeating: "甲", count: 8_000) + "材料研究")
        let matches = try await SearchEngine(dbWriter: db).search(query: "材料研究", limit: 2)
        XCTAssertEqual(matches.map(\.id), [direct.id, suffix.id])
        XCTAssertEqual(matches.last?.prompt.content, suffix.content)
    }

    func test_cursorDecodingPreservesEveryColumnAndRanksWithoutAliasingRows() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        try await db.write { db in
            var parent = Folder(id: "base", name: "常用指令")
            try parent.insert(db)
            var child = Folder(id: "child", name: "科研验证", parentId: parent.id)
            try child.insert(db)
            let stamp = Date(timeIntervalSince1970: 1_700_000_123.456)
            var detailed = Prompt(
                id: "1",
                name: "Review",
                content: "核对实验条件",
                folderId: child.id,
                tags: ["F2", "英文", "Review"],
                useCount: 9,
                lastUsedAt: stamp,
                isFavorite: true,
                pinOrder: 7,
                createdAt: stamp,
                updatedAt: stamp
            )
            try detailed.insert(db)
            var minimal = Prompt(id: "2", name: "Other", content: "review this", createdAt: stamp, updatedAt: stamp)
            try minimal.insert(db)
        }
        let expected = try await db.read { db in
            try Dictionary(uniqueKeysWithValues: Prompt.fetchAll(db).map { ($0.id, $0) })
        }
        let engine = SearchEngine(dbWriter: db)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for query in ["", "review"] {
            let hits = try await engine.search(query: query, limit: .max)
            XCTAssertEqual(Set(hits.map(\.id)), Set(expected.keys))
            for item in hits {
                let reference = try XCTUnwrap(expected[item.id])
                XCTAssertEqual(try encoder.encode(reference), try encoder.encode(item.prompt))
                XCTAssertEqual(item.folderPath, item.id == "1" ? "常用指令/科研验证" : nil)
            }
        }
    }

    func test_launcherRejectsStaleSelectionImmediatelyOnNewInput() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        let old = Prompt(id: "old", name: "Old", content: "Old")
        let latest = Prompt(id: "latest", name: "New", content: "New")
        let clipboard = RetrievalClipboard()
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: db),
            promptRepo: PromptRepository(dbWriter: db),
            clipboard: clipboard,
            clipboardHistory: ClipboardHistory(maxItems: 0),
            sleep: { _ in },
            searchAction: { _ in [SearchResult(prompt: latest, rank: 0, folderPath: nil)] },
            incrementUseCountAction: { _ in }
        )
        defer { model.cleanup() }
        model.results = [hit(old)]
        model.selectedResultId = old.id
        model.searchLauncher("New")
        XCTAssertTrue(model.isSearching)
        model.copySelected()
        XCTAssertNil(clipboard.currentString())
        await waitUntilReady(model)
        model.copySelected()
        XCTAssertEqual(clipboard.currentString(), "New")
    }

    func test_libraryHandoffRetainsTopicAndDescendantsForPinnedAndRecent() throws {
        let shelf = try makeModel()
        let launcher = try makeModel()
        defer { shelf.cleanup(); launcher.cleanup() }
        let folders = [
            Folder(id: "common", name: "常用指令"),
            Folder(id: "work", name: "项目工作流"),
            Folder(id: "study", name: "作业帮", parentId: "work"),
            Folder(id: "sub", name: "本周", parentId: "study")
        ]
        let correct = tagged(id: "a", folder: "sub", topic: "科研与判别")
        let other = tagged(id: "b", folder: "common", topic: "科研与判别")
        let wrongTopic = tagged(id: "c", folder: "study", topic: "科研与判别附加")
        let rootOnly = tagged(id: "d", folder: "work", topic: "科研与判别")
        shelf.results = [correct, other, wrongTopic, rootOnly].map(hit)
        launcher.results = shelf.results
        shelf.refreshNotchFolders(folders)
        shelf.selectNotchRoot("work")
        shelf.selectNotchTopic("tag:科研与判别")
        for scope in [PromptScope.all, .pinned, .recent] {
            shelf.selectNotchScope(scope)
            launcher.applyLookupContext(shelf.lookupContext)
            XCTAssertEqual(launcher.scope, scope)
            XCTAssertEqual(launcher.selectedFolderId, "work")
            XCTAssertEqual(launcher.folderFilter, ["work", "study", "sub"])
            XCTAssertEqual(launcher.topicTag, "科研与判别")
            XCTAssertEqual(launcher.visibleResults.map(\.id), ["a", "d"])
            XCTAssertEqual(launcher.selectedResult?.id, "a")
        }
        shelf.selectNotchTopic("study")
        launcher.applyLookupContext(shelf.lookupContext)
        XCTAssertNil(launcher.topicTag)
        XCTAssertEqual(launcher.folderFilter, ["study", "sub"])
        XCTAssertEqual(launcher.visibleResults.map(\.id), ["a", "c"])
        shelf.selectNotchRoot(nil)
        launcher.applyLookupContext(shelf.lookupContext)
        XCTAssertNil(launcher.folderFilter)
        XCTAssertNil(launcher.topicTag)
        XCTAssertEqual(launcher.visibleResults.count, 4)
    }

    private func tagged(id: String, folder: String, topic: String) -> Prompt {
        Prompt(
            id: id,
            name: "标题",
            content: "正文",
            folderId: folder,
            tags: [topic],
            lastUsedAt: Date(timeIntervalSince1970: 12),
            isFavorite: true
        )
    }

    private func makeModel() throws -> LauncherViewModel {
        let db = try TestDatabaseHelper.makeTestDatabase()
        return LauncherViewModel(searchEngine: SearchEngine(dbWriter: db), promptRepo: PromptRepository(dbWriter: db))
    }

    private func hit(_ prompt: Prompt) -> SearchResult {
        SearchResult(prompt: prompt, rank: 0, folderPath: nil)
    }

    private func waitUntilReady(_ model: LauncherViewModel) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while model.isSearching && ContinuousClock.now < deadline { await Task.yield() }
        XCTAssertFalse(model.isSearching)
    }
}

private actor RecordedDelays {
    private(set) var delays: [UInt64] = []
    func record(_ duration: UInt64) { delays.append(duration) }
}

@MainActor
private final class RetrievalClipboard: ClipboardProviding {
    private var text: String?
    func copy(_ text: String) { self.text = text }
    func currentString() -> String? { text }
}
