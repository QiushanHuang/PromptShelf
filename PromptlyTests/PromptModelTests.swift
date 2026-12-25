import XCTest
@testable import Promptly

final class PromptModelTests: XCTestCase {
    func test_prompt_defaultInit_generatesId() {
        let prompt = Prompt(name: "Test", content: "Content")
        XCTAssertFalse(prompt.id.isEmpty)
    }

    func test_prompt_tagsDecoding_returnsArray() {
        var prompt = Prompt(name: "Test", content: "Content")
        prompt.tagsJSON = "[\"swift\",\"ios\"]"
        XCTAssertEqual(prompt.tags, ["swift", "ios"])
    }

    func test_prompt_tagsEncoding_producesJSON() {
        var prompt = Prompt(name: "Test", content: "Content")
        prompt.tags = ["a", "b"]
        XCTAssertTrue(prompt.tagsJSON.contains("a"))
        XCTAssertTrue(prompt.tagsJSON.contains("b"))
    }

    func test_prompt_emptyTags_returnsEmptyArray() {
        var prompt = Prompt(name: "Test", content: "Content")
        prompt.tagsJSON = "[]"
        XCTAssertEqual(prompt.tags, [])
    }

    func test_prompt_invalidTagsJSON_returnsEmptyArray() {
        var prompt = Prompt(name: "Test", content: "Content")
        prompt.tagsJSON = "not-json"
        XCTAssertEqual(prompt.tags, [])
    }

    func test_folder_defaultInit_generatesId() {
        let folder = Folder(name: "Test Folder")
        XCTAssertFalse(folder.id.isEmpty)
        XCTAssertNil(folder.parentId)
        XCTAssertEqual(folder.sortOrder, 0)
    }

    func test_prompt_initWithTags_setsTagsJSON() {
        let prompt = Prompt(name: "Test", content: "Content", tags: ["x", "y"])
        XCTAssertEqual(prompt.tags, ["x", "y"])
    }
}
