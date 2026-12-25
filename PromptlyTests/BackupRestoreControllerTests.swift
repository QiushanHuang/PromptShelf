import Foundation
import XCTest
@testable import Promptly

@MainActor
final class BackupRestoreControllerTests: XCTestCase {
    private let firstURL = URL(fileURLWithPath: "/tmp/promptshelf-restore-first.sqlite")
    private let secondURL = URL(fileURLWithPath: "/tmp/promptshelf-restore-second.sqlite")

    func test_selectingFileOnlyRequestsConfirmation() {
        var staged: [URL] = []
        let controller = BackupRestoreController { staged.append($0) }

        let request = controller.select(firstURL)

        XCTAssertEqual(controller.state, .awaitingConfirmation(request))
        XCTAssertTrue(staged.isEmpty)
    }

    func test_cancelNeverStagesAndRejectsLaterConfirmation() {
        var staged: [URL] = []
        let controller = BackupRestoreController { staged.append($0) }
        let request = controller.select(firstURL)

        controller.cancel(request)

        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(controller.confirm(request), .ignored)
        XCTAssertTrue(staged.isEmpty)
    }

    func test_confirmStagesCapturedURLExactlyOnce() {
        var staged: [URL] = []
        let controller = BackupRestoreController { staged.append($0) }
        let request = controller.select(firstURL)

        XCTAssertEqual(controller.confirm(request), .staged)
        XCTAssertEqual(controller.confirm(request), .ignored)
        XCTAssertEqual(controller.retry(request), .ignored)
        XCTAssertEqual(staged, [firstURL])
        XCTAssertEqual(controller.state, .idle)
    }

    func test_replacedRequestCannotStageOrCancelNewSelection() {
        var staged: [URL] = []
        let controller = BackupRestoreController { staged.append($0) }
        let stale = controller.select(firstURL)
        let current = controller.select(secondURL)

        XCTAssertEqual(controller.confirm(stale), .ignored)
        controller.cancel(stale)
        XCTAssertEqual(controller.state, .awaitingConfirmation(current))
        XCTAssertEqual(controller.confirm(current), .staged)
        XCTAssertEqual(staged, [secondURL])
    }

    func test_matchingIDWithDifferentURLCannotStage() {
        var staged: [URL] = []
        let controller = BackupRestoreController { staged.append($0) }
        let approved = controller.select(firstURL)
        let changed = BackupRestoreController.Request(id: approved.id, url: secondURL)

        XCTAssertEqual(controller.confirm(changed), .ignored)
        XCTAssertTrue(staged.isEmpty)
        XCTAssertEqual(controller.confirm(approved), .staged)
        XCTAssertEqual(staged, [firstURL])
    }

    func test_failureRetainsRequestAndExplicitRetryStagesIt() {
        enum Failure: Error { case unavailable }
        var shouldFail = true
        var attempts: [URL] = []
        let controller = BackupRestoreController { url in
            attempts.append(url)
            if shouldFail { throw Failure.unavailable }
        }
        let request = controller.select(firstURL)

        guard case .failed = controller.confirm(request) else {
            return XCTFail("Restore error must be exposed")
        }
        guard case let .failed(retained, message) = controller.state else {
            return XCTFail("Failed restore must remain retryable")
        }
        XCTAssertEqual(retained, request)
        XCTAssertFalse(message.isEmpty)
        XCTAssertEqual(controller.confirm(request), .ignored)
        XCTAssertEqual(attempts, [firstURL])
        shouldFail = false
        XCTAssertEqual(controller.retry(request), .staged)
        XCTAssertEqual(attempts, [firstURL, firstURL])
        XCTAssertEqual(controller.state, .idle)
    }

    func test_newSelectionInvalidatesRetryForPreviousFailure() {
        enum Failure: Error { case unavailable }
        var attempts: [URL] = []
        let controller = BackupRestoreController { url in
            attempts.append(url)
            throw Failure.unavailable
        }
        let failed = controller.select(firstURL)
        _ = controller.confirm(failed)
        let current = controller.select(secondURL)

        XCTAssertEqual(controller.retry(failed), .ignored)
        XCTAssertEqual(attempts, [firstURL])
        XCTAssertEqual(controller.state, .awaitingConfirmation(current))
        controller.cancel(current)
        XCTAssertEqual(controller.state, .idle)
    }
}
