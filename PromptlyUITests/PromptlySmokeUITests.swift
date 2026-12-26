import AppKit
import XCTest

final class PromptlySmokeUITests: XCTestCase {
    private var usedIdentifiers: Set<String> = []

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func test_createPromptFlow() throws {
        let identifier = UUID().uuidString
        let app = launchApp(identifier: identifier, surface: "newPrompt")

        let nameField = app.textFields["promptEditor.nameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        clearAndType(in: nameField, text: "UI Created Prompt")

        let contentEditor = app.textViews["promptEditor.contentEditor"]
        XCTAssertTrue(contentEditor.waitForExistence(timeout: 5))
        clearAndType(in: contentEditor, text: "Created from smoke UI test\nwith a second line")

        let saveButton = app.buttons["promptEditor.saveButton"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()
        waitForDisappearance(of: saveButton)

        app.terminate()
        let menu = launchApp(identifier: identifier, shouldReset: false)
        waitForFixtureReady(in: menu)
        let searchField = menu.textFields["menu.searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        clearAndType(in: searchField, text: "UI Created Prompt")

        let createdRow = menu.buttons.matching(identifier: "menu.promptRow").firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 5))
    }

    func test_searchFailureShowsRetryInsteadOfEmptyState() throws {
        let app = launchApp(failureFixture: "search")

        let searchField = app.textFields["menu.searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        clearAndType(in: searchField, text: "failure")

        XCTAssertTrue(app.buttons["重试"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["没有匹配项"].exists)
    }

    func test_editSeededPromptMakesChangedContentSearchable() throws {
        let identifier = UUID().uuidString
        let app = launchApp(identifier: identifier, surface: "editSeedPrompt")

        let nameField = app.textFields["promptEditor.nameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        XCTAssertEqual(nameField.value as? String, "UI Seed Prompt")
        let content = app.textViews["promptEditor.contentEditor"]
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        XCTAssertTrue((content.value as? String)?.contains("Seed prompt content") == true)
        clearAndType(in: nameField, text: "UI Edited Prompt")
        clearAndType(in: content, text: "Unique edited searchable content")
        XCTAssertEqual(nameField.value as? String, "UI Edited Prompt")
        XCTAssertTrue((content.value as? String)?.contains("Unique edited searchable content") == true)
        let saveButton = app.buttons["promptEditor.saveButton"]
        saveButton.click()
        waitForDisappearance(of: saveButton)
        app.terminate()
        let menu = launchApp(
            identifier: identifier,
            shouldReset: false,
            shouldSeed: false
        )
        let search = menu.textFields["menu.searchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        clearAndType(in: search, text: "Unique edited searchable content")
        let edited = menu.buttons.matching(identifier: "menu.promptRow").firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        XCTAssertEqual(edited.label, "UI Edited Prompt")
        clearAndType(in: search, text: "UI Edited Prompt")
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
    }

    func test_nativeFolderPickerSelectionAndFolderDisclosure() throws {
        let identifier = UUID().uuidString
        let app = launchApp(identifier: identifier, surface: "newPrompt")
        let editorWindow = app.windows["Promptly UI Tests"]
        let folderPicker = editorWindow.descendants(matching: .any)
            .matching(identifier: "promptEditor.folderPicker").firstMatch
        XCTAssertTrue(folderPicker.waitForExistence(timeout: 5))
        waitForExactValue("未分类", in: folderPicker)
        folderPicker.click()
        let selectedPath = "UI Root Folder / UI Child Folder"
        let pickerChild = app.menuItems[selectedPath]
        XCTAssertTrue(pickerChild.waitForExistence(timeout: 2))
        pickerChild.click()
        waitForExactValue(selectedPath, in: folderPicker)
        editorWindow.buttons["取消"].click()
        app.terminate()

        let menu = launchApp(identifier: identifier, shouldReset: false)
        let disclosure = menu.buttons["folder.disclosure.ui-root-folder"]
        XCTAssertTrue(disclosure.waitForExistence(timeout: 2))
        XCTAssertEqual(disclosure.value as? String, "已收起")
        disclosure.click()
        waitForValue("已展开", in: disclosure)
    }

    func test_folderCreationAndDeletionWarningCancel() throws {
        let identifier = UUID().uuidString
        let editorApp = launchApp(identifier: identifier, surface: "newFolder")
        let folderName = editorApp.textFields["folderEditor.nameField"]
        XCTAssertTrue(folderName.waitForExistence(timeout: 5))
        folderName.click()
        folderName.typeText("UI Created Folder")
        let folderSave = editorApp.buttons["folderEditor.saveButton"]
        folderSave.click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: folderSave)
        waitForExpectations(timeout: 2)
        editorApp.terminate()

        let app = launchApp(identifier: identifier, shouldReset: false, surface: "folderManagement")
        XCTAssertTrue(app.buttons["编辑分类：UI Created Folder"].waitForExistence(timeout: 5))

        let root = app.buttons["folders.row.ui-root-folder"]
        root.rightClick()
        let deleteItem = app.menuItems["folders.deleteFolder"]
        XCTAssertTrue(deleteItem.waitForExistence(timeout: 2))
        deleteItem.click()
        XCTAssertTrue(app.staticTexts["删除分类？"].waitForExistence(timeout: 5))
        XCTAssertTrue(cancelButton(in: app).exists)
        cancelButton(in: app).click()
        XCTAssertTrue(root.exists)
    }

    func test_settingsShowsGeneralShortcutAndDataTruth() throws {
        let identifier = UUID().uuidString
        let app = launchApp(identifier: identifier, surface: "settingsGeneral")
        let appearance = app.descendants(matching: .any).matching(identifier: "settings.appearancePicker").firstMatch
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        for identifier in ["settings.launchAtLogin", "settings.showInDock", "settings.notchEnabled", "settings.language"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: identifier).firstMatch.exists)
        }
        XCTAssertFalse(app.checkBoxes["播放声音"].exists)
        let dark = app.descendants(matching: .any).matching(identifier: "settings.appearance.dark").firstMatch
        XCTAssertTrue(dark.waitForExistence(timeout: 2))
        dark.click()
        waitForSelection(in: dark)
        app.terminate()

        let persisted = launchApp(identifier: identifier, shouldReset: false, surface: "settingsGeneral")
        let persistedDark = persisted.descendants(matching: .any)
            .matching(identifier: "settings.appearance.dark")
            .firstMatch
        XCTAssertTrue(persistedDark.waitForExistence(timeout: 2))
        waitForSelection(in: persistedDark)
        persisted.terminate()
        let shortcuts = launchApp(identifier: identifier, shouldReset: false, surface: "settingsShortcuts")
        let recorder = shortcuts.descendants(matching: .any)
            .matching(identifier: "settings.shortcutRecorder").firstMatch
        XCTAssertTrue(recorder.waitForExistence(timeout: 5))
        XCTAssertTrue(shortcuts.buttons["settings.modifyShortcut"].exists)
        XCTAssertTrue(shortcuts.buttons["settings.resetShortcut"].exists)
        XCTAssertTrue(recorder.isEnabled)
        XCTAssertTrue(shortcuts.buttons["settings.openAccessibility"].exists)
        XCTAssertFalse(shortcuts.buttons["复制诊断信息"].exists, "Diagnostics must be collapsed by default")

        shortcuts.terminate()
        let data = launchApp(identifier: identifier, shouldReset: false, surface: "settingsData")
        for identifier in ["settings.importPrompts", "settings.exportPrompts", "settings.exportBackup",
                           "settings.restoreBackup", "settings.resetLibrary"] {
            XCTAssertTrue(data.buttons[identifier].waitForExistence(timeout: 5))
        }
        XCTAssertFalse(data.staticTexts["数据库位置"].exists, "Storage details must be collapsed by default")
        let storage = data.descendants(matching: .any).matching(identifier: "settings.storageDetails").firstMatch
        XCTAssertTrue(storage.exists)
        storage.click()
        let location = data.staticTexts["数据库位置"]
        XCTAssertTrue(location.waitForExistence(timeout: 2))
        XCTAssertTrue((location.value as? String)?.hasSuffix("/promptly.sqlite") == true)
    }

    func test_copyConfirmationVisibilityFlow() throws {
        let app = launchApp()

        let resultRow = searchForSeedPrompt(in: app)
        resultRow.tap()

        expectation(for: NSPredicate(format: "value == '已复制'"), evaluatedWith: resultRow)
        waitForExpectations(timeout: 2)
    }

    func test_deletePromptCancelThenConfirm() throws {
        let app = launchApp()
        let row = searchForSeedPrompt(in: app)

        row.rightClick()
        let deleteMenuItem = contextMenuDeleteItem(in: app)
        XCTAssertTrue(deleteMenuItem.waitForExistence(timeout: 2))
        deleteMenuItem.click()
        XCTAssertTrue(app.staticTexts["删除提示词？"].waitForExistence(timeout: 2))
        cancelButton(in: app).click()
        XCTAssertTrue(row.waitForExistence(timeout: 2))

        row.rightClick()
        contextMenuDeleteItem(in: app).click()
        app.sheets.buttons["删除"].click()

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: row)
        waitForExpectations(timeout: 5)
    }

    func test_seededPromptIsSearchable() throws {
        let app = launchApp()
        _ = searchForSeedPrompt(in: app)
    }

    func test_deleteFailureKeepsTargetAndOffersRetryOrCancel() throws {
        let app = launchApp(failureFixture: "deletion")
        let row = searchForSeedPrompt(in: app)

        row.rightClick()
        let deleteMenuItem = contextMenuDeleteItem(in: app)
        XCTAssertTrue(deleteMenuItem.waitForExistence(timeout: 2))
        deleteMenuItem.click()
        app.sheets.buttons["删除"].click()

        XCTAssertTrue(app.sheets.buttons["重试"].waitForExistence(timeout: 5))
        XCTAssertTrue(cancelButton(in: app).exists)
        cancelButton(in: app).click()
        XCTAssertTrue(row.exists)
    }

    func test_sharedLibrarySearchPreviewCopyAndPersistentPin() throws {
        let identifier = UUID().uuidString
        let app = launchApp(identifier: identifier, surface: "library")
        let row = searchLibraryForSeed(in: app)
        row.click()
        let preview = app.descendants(matching: .any)
            .matching(identifier: "launcher.previewContent").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let seedContent = "Seed prompt content for UI smoke tests."
        let previewMatches = NSPredicate(format: "label == %@ OR value == %@", seedContent, seedContent)
        let previewExpectation = XCTNSPredicateExpectation(predicate: previewMatches, object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [previewExpectation], timeout: 5), .completed)

        let copyButton = app.buttons["launcher.copy"]
        XCTAssertTrue(copyButton.waitForExistence(timeout: 2))
        copyButton.click()
        let clipboardMatches = NSPredicate { _, _ in
            NSPasteboard.general.string(forType: .string) == seedContent
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: clipboardMatches, object: nil)], timeout: 3),
            .completed,
            "Copy must put the complete prompt body on the system clipboard"
        )

        // Copy normally dismisses the panel. Reopen before the next independent action.
        app.terminate()
        let afterCopy = launchApp(
            identifier: identifier, shouldReset: false, shouldSeed: false, surface: "library"
        )
        let rowAfterCopy = searchLibraryForSeed(in: afterCopy)
        waitForExactValue("", in: rowAfterCopy)
        rowAfterCopy.rightClick()
        let pin = afterCopy.menuItems["launcher.pinMenuItem"]
        XCTAssertTrue(pin.waitForExistence(timeout: 2))
        pin.click()
        waitForExactValue("置顶", in: rowAfterCopy)
        afterCopy.terminate()

        let reopened = launchApp(
            identifier: identifier, shouldReset: false, shouldSeed: false, surface: "library"
        )
        let persistedRow = searchLibraryForSeed(in: reopened)
        waitForExactValue("置顶", in: persistedRow)
        persistedRow.rightClick()
        let unpin = reopened.menuItems["launcher.pinMenuItem"]
        XCTAssertTrue(unpin.waitForExistence(timeout: 2))
        unpin.click()
        waitForExactValue("", in: persistedRow)
        XCTAssertTrue(persistedRow.exists, "Unpin must keep the saved prompt")
    }

    override func tearDownWithError() throws {
        XCUIApplication().terminate()
        for rawIdentifier in usedIdentifiers {
            let identifier = normalizedIdentifier(rawIdentifier)
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("PromptlyUITests", isDirectory: true)
                .appendingPathComponent(identifier, isDirectory: true)
            if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
            let suiteName = "com.nabobery.Promptly.UITests.\(identifier)"
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        }
        usedIdentifiers.removeAll()
    }

}

extension PromptlySmokeUITests {
    // MARK: - Helpers

    private func launchApp(
        failureFixture: String? = nil,
        identifier: String = UUID().uuidString,
        shouldReset: Bool = true,
        shouldSeed: Bool = true,
        surface: String = "menu"
    ) -> XCUIApplication {
        usedIdentifiers.insert(identifier)
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-ui-testing-id", identifier, "-AppleLanguages", "(zh-Hans)"
        ]
        if shouldSeed { app.launchArguments.append("-ui-testing-seed") }
        if shouldReset { app.launchArguments.append("-ui-testing-reset") }
        app.launchArguments += ["-ui-testing-surface", surface]
        if let failureFixture {
            app.launchArguments += ["-ui-testing-failure", failureFixture]
        }
        app.launch()
        return app
    }

    private func searchLibraryForSeed(in app: XCUIApplication) -> XCUIElement {
        let search = app.textFields["launcher.searchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        clearAndType(in: search, text: "UI Seed Prompt")
        let row = app.buttons["promptRow.ui-seed-prompt"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        return row
    }

    private func cancelButton(in app: XCUIApplication) -> XCUIElement {
        app.sheets.buttons.matching(NSPredicate(format: "label == 'Cancel' OR label == '取消'")).firstMatch
    }

    private func waitForDisappearance(of element: XCUIElement) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
    }

    private func waitForExactValue(_ value: String, in element: XCUIElement) {
        let valueMatches = NSPredicate { _, _ in
            element.exists && (element.value as? String ?? "") == value
        }
        let matched = XCTNSPredicateExpectation(predicate: valueMatches, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [matched], timeout: 5), .completed)
    }

    private func clearAndType(in textField: XCUIElement, text: String) {
        textField.click()
        textField.typeKey("a", modifierFlags: .command)
        textField.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: [])
        textField.typeText(text)
    }

    private func waitForValue(_ value: String, in element: XCUIElement) {
        expectation(for: NSPredicate(format: "value CONTAINS %@", value), evaluatedWith: element)
        waitForExpectations(timeout: 2)
    }

    private func waitForSelection(in element: XCUIElement) {
        expectation(for: NSPredicate(format: "value == 1 OR value == '1'"), evaluatedWith: element)
        waitForExpectations(timeout: 2)
    }

    private func searchForSeedPrompt(in app: XCUIApplication) -> XCUIElement {
        waitForFixtureReady(in: app)
        let searchField = app.textFields["menu.searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        clearAndType(in: searchField, text: "UI Seed Prompt")
        let searchStatus = app.staticTexts.matching(identifier: "menu.searchStatus").firstMatch
        let completedSeedSearch = NSPredicate(
            format: "value CONTAINS %@",
            "completed:UI Seed Prompt:ui-seed-prompt"
        )
        let completionExpectation = XCTNSPredicateExpectation(
            predicate: completedSeedSearch,
            object: searchStatus
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [completionExpectation], timeout: 5),
            .completed,
            "Seeded search did not complete. Last value: \(String(describing: searchStatus.value))"
        )
        let row = app.buttons.matching(identifier: "menu.promptRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, "UI Seed Prompt")
        return row
    }

    private func waitForFixtureReady(in app: XCUIApplication) {
        let fixtureReady = app.staticTexts.matching(identifier: "menu.fixtureReady").firstMatch
        XCTAssertTrue(fixtureReady.waitForExistence(timeout: 5))
    }

    private func contextMenuDeleteItem(in app: XCUIApplication) -> XCUIElement {
        app.menuItems["menu.deletePromptMenuItem"]
    }

    private func normalizedIdentifier(_ rawValue: String) -> String {
        let sanitized = rawValue
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.")).inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let prefix = sanitized.isEmpty ? "run" : String(sanitized.prefix(24))
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in rawValue.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return "\(prefix)-\(String(format: "%016llx", hash))"
    }

}
