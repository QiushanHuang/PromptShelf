import XCTest
@testable import Promptly

@MainActor
final class NotchNavigationTests: XCTestCase {
    private var folders: [Folder] {
        [
            Folder(id: "projects", name: "项目工作流"),
            Folder(id: "other", name: "其他"),
            Folder(id: "nested", name: "常用指令", parentId: "other"),
            Folder(id: "common", name: "常用指令"),
            Folder(id: "research", name: "科研验证", parentId: "common"),
            Folder(id: "deep", name: "实验", parentId: "research"),
            Folder(id: "plan", name: "目标与规划", parentId: "common"),
            Folder(id: "projectResearch", name: "科研验证", parentId: "projects")
        ]
    }

    func test_defaultsToCommonAndMatchesNestedFoldersByID() {
        let navigation = NotchNavigation(folders: folders)
        XCTAssertEqual(Set(navigation.roots.map(\.id)), ["common", "projects"])
        XCTAssertEqual(navigation.rootID, "common")
        XCTAssertNil(navigation.topicID)
        XCTAssertEqual(Set(navigation.topics.map(\.title)), ["科研验证", "目标与规划"])
        XCTAssertTrue(navigation.includes(prompt("common")))
        XCTAssertTrue(navigation.includes(prompt("deep")))
        XCTAssertFalse(navigation.includes(prompt("projectResearch")))
        XCTAssertFalse(navigation.includes(prompt("nested")))
        XCTAssertFalse(navigation.includes(prompt(nil)))
    }

    func test_sameTopicNameUnderAnotherRootDoesNotLeakAcrossSelections() throws {
        var navigation = NotchNavigation(folders: folders)
        let topic = try XCTUnwrap(navigation.topics.first { $0.title == "科研验证" })
        navigation.selectTopic(topic.id)
        XCTAssertTrue(navigation.includes(prompt("research")))
        XCTAssertTrue(navigation.includes(prompt("deep")))
        XCTAssertFalse(navigation.includes(prompt("plan")))
        XCTAssertFalse(navigation.includes(prompt("common")))
        XCTAssertFalse(navigation.includes(prompt("projectResearch")))

        navigation.selectRoot("projects")
        XCTAssertNil(navigation.topicID)
        XCTAssertTrue(navigation.includes(prompt("projects")))
        let other = try XCTUnwrap(navigation.topics.first { $0.title == topic.title })
        navigation.selectTopic(other.id)
        XCTAssertTrue(navigation.includes(prompt("projectResearch")))
        XCTAssertFalse(navigation.includes(prompt("deep")))
        XCTAssertFalse(navigation.includes(prompt("projects")))
        navigation.selectTopic(nil)
        XCTAssertTrue(navigation.includes(prompt("projects")))
    }

    func test_workflowTagsAreExactAndRestrictedToTheProjectTree() throws {
        var navigation = NotchNavigation(folders: folders)
        navigation.selectRoot("projects")
        let tags = ["启动与澄清", "接手与协作", "科研与判别", "设计与开发", "验收与交付", "复盘与成本"]
        XCTAssertEqual(Set(navigation.topics.map(\.title)), Set(tags + ["科研验证"]))
        for tag in tags {
            let topic = try XCTUnwrap(navigation.topics.first { $0.title == tag })
            navigation.selectTopic(topic.id)
            XCTAssertTrue(navigation.includes(prompt("projects", tags: ["A1", tag])))
            XCTAssertTrue(navigation.includes(prompt("projectResearch", tags: [tag])))
            XCTAssertFalse(navigation.includes(prompt("projects", tags: [tag + "补充"])))
            XCTAssertFalse(navigation.includes(prompt("research", tags: [tag])))
            XCTAssertFalse(navigation.includes(prompt(nil, tags: [tag])))
        }
        navigation.selectRoot(nil)
        XCTAssertNil(navigation.topicID)
        XCTAssertTrue(navigation.includes(prompt("other")))
        XCTAssertTrue(navigation.includes(prompt(nil)))
    }

    func test_refreshPreservesSelectionByIDAndRecomputesDescendants() throws {
        var navigation = NotchNavigation(folders: folders)
        let topic = try XCTUnwrap(navigation.topics.first { $0.title == "科研验证" })
        navigation.selectTopic(topic.id)
        var revised = folders.filter { $0.id != "research" && $0.id != "deep" }
        revised.append(Folder(id: "research", name: "研究", parentId: "common"))
        revised.append(Folder(id: "deep", name: "实验", parentId: "plan"))
        revised.append(Folder(id: "new", name: "测量", parentId: "research"))
        navigation.refresh(folders: revised)
        XCTAssertEqual(navigation.rootID, "common")
        XCTAssertEqual(navigation.topicID, topic.id)
        XCTAssertTrue(navigation.includes(prompt("new")))
        XCTAssertFalse(navigation.includes(prompt("deep")))

        navigation.refresh(folders: revised.filter { $0.id != "research" && $0.id != "new" })
        XCTAssertNil(navigation.topicID)
        XCTAssertEqual(navigation.rootID, "common")
        XCTAssertTrue(navigation.includes(prompt("deep")))
    }

    func test_removingSelectedRootClearsTopicAndRestoresAll() throws {
        var navigation = NotchNavigation(folders: folders)
        navigation.selectRoot("projects")
        let topic = try XCTUnwrap(navigation.topics.first { $0.title == "科研与判别" })
        navigation.selectTopic(topic.id)
        navigation.refresh(folders: folders)
        XCTAssertEqual(navigation.rootID, "projects")
        XCTAssertEqual(navigation.topicID, topic.id)
        navigation.refresh(folders: folders.filter { $0.id != "projects" && $0.parentId != "projects" })
        XCTAssertNil(navigation.rootID)
        XCTAssertNil(navigation.topicID)
        XCTAssertTrue(navigation.includes(prompt(nil)))
        XCTAssertTrue(navigation.includes(prompt("research")))
    }

    func test_missingCommonRootDoesNotHideUnfiledOrCustomPrompts() {
        let navigation = NotchNavigation(folders: folders.filter { $0.id != "common" })
        XCTAssertNil(navigation.rootID)
        XCTAssertTrue(navigation.includes(prompt(nil)))
        XCTAssertTrue(navigation.includes(prompt("nested")))
        XCTAssertTrue(navigation.includes(prompt("projects")))
        XCTAssertTrue(NotchNavigation(folders: []).includes(prompt(nil)))
    }

    private func prompt(_ folder: String?, tags: [String] = []) -> Prompt {
        Prompt(name: "检查", content: "核对本轮结果", folderId: folder, tags: tags)
    }
}
