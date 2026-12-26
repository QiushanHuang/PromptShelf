import Foundation
import XCTest
@testable import Promptly

@MainActor
final class LocalizedCoreTests: XCTestCase {
    private func restore(_ previous: LanguageSnapshot) {
        L10n.apply(previous.preference, preferred: [previous.resolved.rawValue])
    }

    func test_destructiveWarningsKeepTheRightScopeAndTheOriginalFilename() {
        let previous = L10n.snapshot
        defer { restore(previous) }
        let filename = "提示词 %@ [work] 100%.sqlite"
        let request = BackupRestoreController.Request(id: UUID(), url: URL(fileURLWithPath: "/tmp/" + filename))
        let restoreAlert = DataSettingsAlert.restore(request)
        let clearAlert = DataSettingsAlert.reset

        L10n.apply(.simplifiedChinese)
        XCTAssertTrue(restoreAlert.warning.contains(filename))
        XCTAssertTrue(restoreAlert.warning.contains("替换全部提示词、分类、草稿和资料库记录"))
        XCTAssertTrue(clearAlert.warning.contains("无法撤销。资料库记录会保留"))
        XCTAssertTrue(DataSettingsAlert.duplicateWarning.contains("覆盖同 ID 的提示词和分类，无法撤销"))

        L10n.apply(.english)
        XCTAssertTrue(restoreAlert.warning.contains(filename))
        XCTAssertTrue(restoreAlert.warning.contains("replace all prompts, folders, drafts, and entries in References"))
        XCTAssertTrue(restoreAlert.warning.contains("Make a backup first"))
        XCTAssertTrue(clearAlert.warning.contains("This cannot be undone"))
        XCTAssertTrue(clearAlert.warning.contains("Entries in References will be kept"))
        XCTAssertTrue(DataSettingsAlert.duplicateWarning.contains("matching IDs"))
        XCTAssertTrue(DataSettingsAlert.duplicateWarning.contains("This cannot be undone"))
        XCTAssertTrue(DataSettingsAlert.duplicateWarning.contains("Other items are preserved"))
    }

    func test_restoreFailureRelocalizesWithoutApplyingOrApprovingTheRequestAgain() throws {
        let previous = L10n.snapshot
        defer { restore(previous) }
        L10n.apply(.simplifiedChinese)
        var attempts = 0
        let controller = BackupRestoreController { _ in
            attempts += 1
            throw DatabaseRestoreError.foreignKeyViolation(1)
        }
        let request = controller.select(URL(fileURLWithPath: "/tmp/unused.sqlite"))
        _ = controller.confirm(request)
        XCTAssertTrue(try XCTUnwrap(controller.failure).message.contains("1 处外键约束错误"))

        L10n.apply(.english)
        let failure = try XCTUnwrap(controller.failure)
        XCTAssertEqual(failure.message, "The backup contains 1 foreign key violation.")
        XCTAssertEqual(failure.request, request)
        XCTAssertEqual(controller.confirm(request), .ignored)
        XCTAssertEqual(attempts, 1)
        controller.cancel(request)
        XCTAssertNil(controller.failure)
        XCTAssertEqual(controller.retry(request), .ignored)
        XCTAssertEqual(attempts, 1)
    }

    func test_transferResultsRetainFieldNamesCountsAndDiagnosticsAcrossLanguageChanges() {
        let previous = L10n.snapshot
        defer { restore(previous) }
        L10n.apply(.english)
        let added = DataTransferStatus.added(folders: 1, prompts: 2)
        let fieldError = ImportExportService.ImportError.csvEmptyRequiredValue(name: "content", record: 7)
        let failed = DataTransferStatus.failed(.importPrompts, fieldError)
        let rollback = DatabaseRestoreError.promotionFailed(
            underlying: "primary-123", rollbackFailures: ["rollback-456"]
        )
        XCTAssertTrue(DataTransferStatus.running(.backup).isRunning)
        XCTAssertFalse(failed.isRunning)
        XCTAssertTrue(failed.isFailure)
        XCTAssertFalse(added.isFailure)
        XCTAssertEqual(added.message, "Import complete. Added 1 folder and 2 prompts.")
        XCTAssertEqual(DataTransferStatus.imported(1).message, "Imported 1 prompt.")
        XCTAssertTrue(failed.message.contains("“content” field in CSV record 7"))
        XCTAssertTrue(rollback.localizedDescription.contains("Rollback also failed"))
        XCTAssertTrue(rollback.localizedDescription.contains("primary-123"))

        L10n.apply(.simplifiedChinese)
        XCTAssertTrue(added.message.contains("1 个分类、2 条提示词"))
        XCTAssertTrue(failed.message.contains("第 7 条记录的必填字段“content”为空"))
        XCTAssertTrue(rollback.localizedDescription.contains("回滚也失败了"))
        XCTAssertTrue(rollback.localizedDescription.contains("rollback-456"))
    }

    func test_settingsAndExistingErrorsChangeLanguageWithoutChangingTheirIdentity() {
        let previous = L10n.snapshot
        defer { restore(previous) }
        L10n.apply(.simplifiedChinese)
        let error = UserFacingError.failed(.pasteWithoutAccessibility, allowsRetry: false)
        let shortcut = ShortcutDisplayProvider(shortcutProvider: { nil })
        let motion = NotchMotionSettings()
        XCTAssertEqual(shortcut.currentLabel, "未设置")
        XCTAssertEqual(motion.preset.title, "柔弹")
        XCTAssertTrue(error.message.contains("剪贴板"))
        XCTAssertTrue(error.message.contains("辅助功能"))

        L10n.apply(.english)
        XCTAssertEqual(shortcut.currentLabel, "Not Set")
        XCTAssertEqual(motion.preset.title, "Soft")
        XCTAssertEqual(motion.stored["preset"] as? String, "soft")
        XCTAssertEqual(error.id, "pasteWithoutAccessibility")
        XCTAssertFalse(error.allowsRetry)
        XCTAssertTrue(error.message.contains("clipboard"))
        XCTAssertTrue(error.message.contains("Accessibility"))
    }
}
