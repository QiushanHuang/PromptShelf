import XCTest
@testable import Promptly

@MainActor
final class PasteServiceTests: XCTestCase {
    private final class ClipboardMock: ClipboardProviding {
        private(set) var copiedText: String?

        func copy(_ text: String) {
            copiedText = text
        }

        func currentString() -> String? {
            copiedText
        }
    }

    func test_copyAndPaste_withoutAccessibilityPermission_copiesAndRequestsPermissionOnly() {
        let clipboard = ClipboardMock()
        var permissionPromptCount = 0
        var scheduled = false
        var simulated = false

        let sut = PasteService(
            clipboard: clipboard,
            accessibilityPermissionChecker: { false },
            accessibilityPermissionRequester: { permissionPromptCount += 1 },
            schedulePaste: { _ in scheduled = true },
            simulatePasteHandler: { simulated = true }
        )

        var outcome: PasteOutcome?
        sut.copyAndPaste(
            "Hello",
            beforePaste: { XCTFail("Must not dismiss") },
            completion: { outcome = $0 }
        )

        XCTAssertEqual(clipboard.copiedText, "Hello")
        XCTAssertEqual(permissionPromptCount, 1)
        XCTAssertFalse(scheduled)
        XCTAssertFalse(simulated)
        XCTAssertEqual(outcome, .copiedOnly)
    }

    func test_copyAndPaste_withAccessibilityPermission_schedulesAndSimulatesPaste() {
        let clipboard = ClipboardMock()
        var scheduledActions: [@MainActor @Sendable () -> Void] = []
        var simulated = false

        let sut = PasteService(
            clipboard: clipboard,
            accessibilityPermissionChecker: { true },
            accessibilityPermissionRequester: { XCTFail("Should not request permission when already granted") },
            schedulePaste: { scheduledActions.append($0) },
            simulatePasteHandler: { simulated = true }
        )

        var beforePasteCount = 0
        var outcome: PasteOutcome?
        sut.copyAndPaste(
            "Hello",
            beforePaste: { beforePasteCount += 1 },
            completion: { outcome = $0 }
        )

        XCTAssertEqual(clipboard.copiedText, "Hello")
        XCTAssertEqual(scheduledActions.count, 1)
        XCTAssertEqual(beforePasteCount, 0)
        XCTAssertFalse(simulated)
        XCTAssertNil(outcome)

        let phaseOne = scheduledActions.removeFirst()
        phaseOne()

        XCTAssertEqual(beforePasteCount, 1)
        XCTAssertFalse(simulated)
        XCTAssertNil(outcome)
        XCTAssertEqual(scheduledActions.count, 1)
        guard scheduledActions.count == 1 else { return }

        let phaseTwo = scheduledActions.removeFirst()
        phaseTwo()

        XCTAssertTrue(simulated)
        XCTAssertEqual(beforePasteCount, 1)
        XCTAssertEqual(outcome, .pasteScheduled)
    }

    func test_copyAndPaste_withoutAccessibilityPermission_doesNotSpamPermissionRequests() {
        let clipboard = ClipboardMock()
        var permissionPromptCount = 0

        let sut = PasteService(
            clipboard: clipboard,
            accessibilityPermissionChecker: { false },
            accessibilityPermissionRequester: { permissionPromptCount += 1 },
            schedulePaste: { _ in },
            simulatePasteHandler: {}
        )

        sut.copyAndPaste("One", beforePaste: {}, completion: { _ in })
        sut.copyAndPaste("Two", beforePaste: {}, completion: { _ in })

        XCTAssertEqual(permissionPromptCount, 1, "PasteService should avoid spamming repeated permission requests")
        XCTAssertEqual(clipboard.copiedText, "Two")
    }

    func test_permissionRevokedBeforeDelayedExecution_copiesOnlyWithoutAuthorizingDismissal() {
        let clipboard = ClipboardMock()
        var trusted = true
        var permissionPromptCount = 0
        var delayedAction: (() -> Void)?
        var beforePasteCount = 0
        var simulated = false
        var outcome: PasteOutcome?
        let sut = PasteService(
            clipboard: clipboard,
            accessibilityPermissionChecker: { trusted },
            accessibilityPermissionRequester: { permissionPromptCount += 1 },
            schedulePaste: { delayedAction = $0 },
            simulatePasteHandler: { simulated = true }
        )

        sut.copyAndPaste(
            "Safe copy",
            beforePaste: { beforePasteCount += 1 },
            completion: { outcome = $0 }
        )
        trusted = false
        delayedAction?()

        XCTAssertEqual(clipboard.copiedText, "Safe copy")
        XCTAssertEqual(beforePasteCount, 0)
        XCTAssertFalse(simulated)
        XCTAssertEqual(permissionPromptCount, 1)
        XCTAssertEqual(outcome, .copiedOnly)
    }
}
