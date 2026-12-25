import GRDB
import XCTest
@testable import Promptly

@MainActor
final class StarterLibraryTests: XCTestCase {
    func test_starterImportsOnceAndFillsBothNotchGroups() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = try Data(contentsOf: root.appendingPathComponent("examples/Starter.json"))
        let db = try TestDatabaseHelper.makeTestDatabase()
        let service = ImportExportService(dbWriter: db)
        let first = try await service.importJSON(from: sample)
        XCTAssertEqual(first.folders, 8)
        XCTAssertEqual(first.prompts, 12)
        let second = try await service.importJSON(from: sample)
        XCTAssertEqual(second.folders + second.prompts, 0)
        let folders = try await db.read { db in try Folder.fetchAll(db) }
        let prompts = try await db.read { db in try Prompt.fetchAll(db) }
        var nav = NotchNavigation(folders: folders)
        XCTAssertEqual(prompts.filter(\.isFavorite).count, 4)
        XCTAssertEqual(prompts.filter(nav.includes).count, 6)
        nav.selectRoot(try XCTUnwrap(nav.roots.first { $0.name == "项目工作流" }).id)
        XCTAssertEqual(prompts.filter(nav.includes).count, 6)
        for topic in nav.topics {
            nav.selectTopic(topic.id)
            XCTAssertEqual(prompts.filter(nav.includes).count, 1)
        }
    }
}
