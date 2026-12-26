import AppKit
import XCTest
@testable import Promptly

@MainActor
final class LocalizedSurfacesTests: XCTestCase {
    private func restoreLanguage(_ previous: LanguageSnapshot) {
        L10n.apply(previous.preference, preferred: [previous.resolved.rawValue])
    }

    func test_englishWorkflowUsesOriginalTagsEvenWithChineseLabels() throws {
        let previous = L10n.snapshot
        defer { restoreLanguage(previous) }
        L10n.apply(.simplifiedChinese)
        let folders = [
            Folder(id: "common", name: "Common Commands"),
            Folder(id: "projects", name: "Project Workflows"),
            Folder(id: "nested", name: "My workflows", parentId: "projects")
        ]
        var navigation = NotchNavigation(folders: folders)
        XCTAssertEqual(navigation.rootID, "common")
        navigation.selectRoot("projects")
        let tags = [
            "Kickoff", "Handoff", "Research & Testing", "Design & Development",
            "Acceptance & Delivery", "Retrospective"
        ]
        XCTAssertEqual(navigation.topics.prefix(6).map(\.title), tags)
        XCTAssertEqual(navigation.topics.first?.displayTitle, "启动与澄清")
        for tag in tags {
            let topic = try XCTUnwrap(navigation.topics.first { $0.title == tag })
            navigation.selectTopic(topic.id)
            XCTAssertEqual(navigation.topicTag, tag)
            XCTAssertTrue(navigation.includes(prompt("nested", tag)))
            XCTAssertFalse(navigation.includes(prompt("common", tag)))
            XCTAssertFalse(navigation.includes(prompt("projects", tag + " extra")))
            XCTAssertFalse(navigation.includes(prompt("projects", topic.displayTitle)))
        }
        L10n.apply(.english)
        XCTAssertEqual(navigation.topicID, "tag:Retrospective")
        XCTAssertEqual(navigation.topics.first?.displayTitle, "Kickoff")
        XCTAssertTrue(navigation.includes(prompt("projects", "Retrospective")))
    }

    func test_switchingLanguagesKeepsChineseTagsAndUserFolderNamesIntact() throws {
        let previous = L10n.snapshot
        defer { restoreLanguage(previous) }
        L10n.apply(.simplifiedChinese)
        let custom = "用户 %@ **Research**"
        let folders = [
            Folder(id: "common", name: "常用指令"),
            Folder(id: "plan", name: "目标与规划", parentId: "common"),
            Folder(id: "custom", name: custom, parentId: "common"),
            Folder(id: "projects", name: "项目工作流")
        ]
        var navigation = NotchNavigation(folders: folders)
        let topic = try XCTUnwrap(navigation.topics.first { $0.id == "plan" })
        XCTAssertEqual(topic.shortTitle, "规划")
        navigation.selectTopic("custom")
        L10n.apply(.english)
        XCTAssertEqual(navigation.roots.map(NotchNavigation.shortTitle(for:)), ["Common", "Workflows"])
        XCTAssertEqual(topic.title, "目标与规划")
        XCTAssertEqual(topic.shortTitle, "Plan")
        XCTAssertEqual(topic.displayTitle, "Goals & Planning")
        XCTAssertEqual(navigation.topics.last?.shortTitle, custom)
        XCTAssertEqual(navigation.folderID, "custom")
        XCTAssertTrue(navigation.includes(prompt("custom", "英文")))
        navigation.selectRoot("projects")
        navigation.selectTopic("tag:科研与判别")
        XCTAssertEqual(navigation.topicTag, "科研与判别")
        XCTAssertTrue(navigation.includes(prompt("projects", "科研与判别")))
        XCTAssertFalse(navigation.includes(prompt("projects", "Research & Testing")))
    }

    func test_twoLibrariesPreferCurrentLanguageWithoutChangingAnActiveFilter() {
        let previous = L10n.snapshot
        defer { restoreLanguage(previous) }
        let folders = [
            Folder(id: "zhCommon", name: "常用指令"),
            Folder(id: "zhWork", name: "项目工作流"),
            Folder(id: "enCommon", name: "Common Commands"),
            Folder(id: "enWork", name: "Project Workflows")
        ]
        L10n.apply(.english)
        var navigation = NotchNavigation(folders: folders)
        XCTAssertEqual(navigation.roots.map(\.id), ["enCommon", "enWork"])
        XCTAssertEqual(navigation.rootID, "enCommon")
        L10n.apply(.simplifiedChinese)
        navigation.refresh(folders: folders)
        XCTAssertEqual(navigation.rootID, "enCommon")
        XCTAssertTrue(navigation.includes(prompt("enCommon", "English")))
        XCTAssertFalse(navigation.includes(prompt("zhCommon", "英文")))
        navigation.selectRoot(nil)
        XCTAssertEqual(navigation.roots.map(\.id), ["zhCommon", "zhWork"])
        XCTAssertTrue(navigation.includes(prompt("enCommon", "English")))
        XCTAssertTrue(navigation.includes(prompt("zhCommon", "英文")))
    }

    func test_existingAppKitControlsAndNativeLabelsRefreshInPlace() {
        let previous = L10n.snapshot
        defer { restoreLanguage(previous) }
        L10n.apply(.simplifiedChinese)
        let button = NotchEntryControl(size: NSSize(width: 180, height: 30), usesNotchStyle: true) {}
        let panel = NotchPreviewPanel { _ in }
        defer { panel.close() }
        XCTAssertEqual(button.toolTip, "打开 PromptShelf")
        XCTAssertEqual(panel.title, "提示词预览")
        XCTAssertEqual(PromptScope.countLabel(1), "1 条提示词")
        XCTAssertEqual(PromptViewModel.SortOrder.updatedAt.title, "修改时间")
        L10n.apply(.english)
        XCTAssertEqual(button.toolTip, "Open PromptShelf")
        XCTAssertEqual(button.accessibilityLabel(), "Open PromptShelf")
        XCTAssertEqual(button.accessibilityIdentifier(), "notch.openLauncher")
        XCTAssertEqual(panel.title, "Prompt Preview")
        XCTAssertEqual(PromptScope.countLabel(1), "1 prompt")
        XCTAssertEqual(PromptScope.countLabel(2), "2 prompts")
        XCTAssertEqual(PromptViewModel.SortOrder.updatedAt.title, "Date Modified")
        L10n.apply(.simplifiedChinese)
        XCTAssertEqual(button.accessibilityLabel(), "打开 PromptShelf")
        XCTAssertEqual(panel.title, "提示词预览")
    }

    func test_alreadyDisplayedSaveErrorFollowsTheCurrentLanguage() async {
        let previous = L10n.snapshot
        defer { restoreLanguage(previous) }
        L10n.apply(.simplifiedChinese)
        let state = EditorSaveState()
        let saved = await state.submit { throw WorkspaceStoreError.changedPrompt }
        XCTAssertFalse(saved)
        XCTAssertTrue(state.errorMessage?.contains("草稿") == true)
        L10n.apply(.english)
        XCTAssertTrue(state.errorMessage?.contains("draft") == true)
    }

    private func prompt(_ folder: String, _ tag: String) -> Prompt {
        Prompt(name: "My prompt", content: "正文", folderId: folder, tags: [tag])
    }
}
