import Foundation
import GRDB
import XCTest
@testable import Promptly

/// Reproduce with Release, coverage off, ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
/// ENABLE_TESTABILITY=YES SWIFT_OPTIMIZATION_LEVEL=-O
/// OTHER_SWIFT_FLAGS='$(inherited) -DDEBUG -DRETRIEVAL_BENCHMARK'
/// Keep package compilation conditions intact for GRDB's FTS5 support.
/// DEBUG keeps the XCTest host isolated and enables restore-test helpers.
/// Uses the real migrator and repositories, with deterministic in-memory rows.
/// Timings exclude fixture creation, UI drawing and system clipboard access.
@MainActor
final class NativeRetrievalPerformanceTests: XCTestCase {
    #if DEBUG && RETRIEVAL_BENCHMARK && !UI_TEST_HOST
    func test_releaseBenchmark() async throws {
        for count in [100, 1_000, 5_000] {
            let database = try TestDatabaseHelper.makeTestDatabase()
            let folders = Self.folders()
            try await database.write { db in
                for var folder in folders { try folder.insert(db) }
                for index in 0..<count {
                    var prompt = Self.prompt(index)
                    try prompt.insert(db)
                }
            }
            let engine = SearchEngine(dbWriter: database)
            let model = LauncherViewModel(searchEngine: engine, promptRepo: PromptRepository(dbWriter: database))
            defer { model.cleanup() }
            try await measureQueries(count, engine: engine)
            try await measurePresentation(count, model: model)
            model.results = try await engine.search(query: "", limit: Int.max)
            try await measureNavigation(count, model: model, folders: folders)
        }
    }

    private func measureQueries(_ count: Int, engine: SearchEngine) async throws {
        let cases = [
            ("empty", "", count), ("prefixAll", "revi", count), ("hanSubstring", "型辨", count / 10),
            ("recipe", "U3", count / 100), ("miss", "缺少的词", 0)
        ]
        for (label, query, expected) in cases {
            try await sample(label, size: count, expected: expected) {
                try await engine.search(query: query, limit: Int.max).count
            }
        }
    }

    private func measurePresentation(_ count: Int, model: LauncherViewModel) async throws {
        // Includes any real debounce and async handoff. Polling adds scheduling noise.
        try await sample("initialLoad", size: count, expected: count) {
            model.dismiss()
            model.presentationDidOpen()
            model.loadInitialResults()
            let deadline = ContinuousClock.now + .seconds(3)
            while model.isSearching && ContinuousClock.now < deadline {
                try await Task.sleep(nanoseconds: 250_000)
            }
            return model.visibleResults.count
        }
    }

    private func measureNavigation(_ count: Int, model: LauncherViewModel, folders: [Folder]) async throws {
        try await measureArrow("arrowAll", size: count, model: model)
        model.scope = .recent
        try await measureArrow("arrowRecent", size: count, model: model)
        model.scope = .all
        model.refreshNotchFolders(folders)
        model.selectNotchRoot("work")
        try await sample("topicRoundTrip", size: count, expected: count / 2 + count / 4) {
            model.selectNotchTopic("tag:科研与判别")
            let selectedCount = model.visibleResults.count
            model.selectNotchTopic(nil)
            return selectedCount + model.visibleResults.count
        }
        model.selectNotchTopic("tag:科研与判别")
        try await measureArrow("arrowTopic", size: count, model: model)
        model.selectNotchRoot(nil)
        model.query = "review"
        try await measureArrow("arrowQuery", size: count, model: model)
        try await sample("scopeRoundTrip", size: count, expected: count / 2 + count) {
            model.selectNotchScope(.recent)
            let recentCount = model.visibleResults.count
            model.selectNotchScope(.all)
            return recentCount + model.visibleResults.count
        }
    }

    private func measureArrow(_ label: String, size: Int, model: LauncherViewModel) async throws {
        let results = model.visibleResults
        let middle = results.count / 2
        guard middle + 1 < results.count else { XCTFail("Missing navigation fixture"); return }
        model.selectedResultId = results[middle].id
        var down = true
        try await sample(label, size: size, expected: 1) {
            if down { model.moveSelectionDown() } else { model.moveSelectionUp() }
            let expectedID = results[down ? middle + 1 : middle].id
            down.toggle()
            return model.selectedResult?.id == expectedID ? 1 : 0
        }
    }

    private func sample(_ label: String, size: Int, expected: Int, action: () async throws -> Int) async throws {
        let warmup = 3
        let repetitions = 21
        var samples = [UInt64]()
        for index in 0..<(warmup + repetitions) {
            let start = DispatchTime.now().uptimeNanoseconds
            let value = try await action()
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            XCTAssertEqual(value, expected, label)
            if index >= warmup { samples.append(elapsed) }
        }
        // Retain raw observations so outliers and summary statistics can be audited.
        let sorted = samples.sorted()
        let raw = samples.map(String.init).joined(separator: ",")
        let header = "RETRIEVAL n=\(size) op=\(label) warmup=\(warmup) reps=\(repetitions)"
        NSLog("%@", "\(header) p50_ns=\(sorted[10]) p95_ns=\(sorted[19]) raw_ns=\(raw)")
    }

    nonisolated private static func folders() -> [Folder] {
        [
            Folder(id: "common", name: "常用指令"),
            Folder(id: "work", name: "项目工作流"),
            Folder(id: "plan", name: "目标与规划", parentId: "common"),
            Folder(id: "study", name: "作业帮", parentId: "work")
        ]
    }

    nonisolated private static func prompt(_ index: Int) -> Prompt {
        let workflow = index.isMultiple(of: 2)
        let tag = index.isMultiple(of: 4) ? "科研与判别" : "启动与澄清"
        let code = index.isMultiple(of: 100) ? "U3" : "R\(index)"
        let marker = index.isMultiple(of: 10) ? "模型辨析" : "数据复核"
        let content = "\(marker) review evidence and assumptions. " +
            String(repeating: "列出关键证据、估计成本，给出最小可行对照。", count: 3)
        let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
        let pin = index.isMultiple(of: 20)
        return Prompt(
            id: "p\(index)",
            name: index.isMultiple(of: 5) ? "Review \(index)" : "核对任务 \(index)",
            content: content,
            folderId: workflow ? "study" : "plan",
            tags: [code, tag, "中文", "方法"],
            useCount: index % 7,
            lastUsedAt: workflow ? nil : date,
            isFavorite: pin,
            pinOrder: pin ? index / 20 : nil,
            createdAt: date,
            updatedAt: date
        )
    }
    #endif
}
