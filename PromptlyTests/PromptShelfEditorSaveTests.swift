import XCTest
@testable import Promptly

@MainActor
final class PromptShelfEditorSaveTests: XCTestCase {
    func test_successReturnsImmediatelyAndClearsError() async {
        let state = EditorSaveState()
        let saved = await state.submit { }
        XCTAssertTrue(saved)
        XCTAssertFalse(state.isSaving)
        XCTAssertNil(state.errorMessage)
    }

    func test_failureIsVisibleAndRetryCanSucceed() async {
        let state = EditorSaveState()
        let failed = await state.submit { throw SaveFailure() }
        XCTAssertFalse(failed)
        XCTAssertEqual(state.errorMessage, "无法写入文件")
        XCTAssertFalse(state.isSaving)
        let retried = await state.submit { }
        XCTAssertTrue(retried)
        XCTAssertNil(state.errorMessage)
    }

    func test_secondSubmitDoesNotWriteWhileFirstIsPending() async {
        let state = EditorSaveState()
        var calls = 0
        var resume: CheckedContinuation<Void, Never>?
        let first = Task { @MainActor in
            await state.submit {
                calls += 1
                await withCheckedContinuation { resume = $0 }
            }
        }
        while resume == nil { await Task.yield() }
        XCTAssertTrue(state.isSaving)
        let second = await state.submit { calls += 1 }
        XCTAssertFalse(second)
        XCTAssertEqual(calls, 1)
        resume?.resume()
        let firstResult = await first.value
        XCTAssertTrue(firstResult)
        XCTAssertFalse(state.isSaving)
    }
}

private struct SaveFailure: LocalizedError {
    var errorDescription: String? { "无法写入文件" }
}
