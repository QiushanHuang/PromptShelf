import XCTest
@testable import Promptly

final class NotchInteractionStateTests: XCTestCase {
    func test_hoverOnlyOpensWhenStillInsideAndEnabled() {
        var state = NotchInteractionState()
        state.entered()
        state.hoverElapsed(mode: .click)
        XCTAssertFalse(state.isExpanded)
        state.hoverElapsed(mode: .hover)
        XCTAssertTrue(state.isExpanded)
        XCTAssertFalse(state.isEngaged)
    }

    func test_leaveBeforeDelayDoesNotOpen() {
        var state = NotchInteractionState()
        state.entered()
        state.exited()
        state.hoverElapsed(mode: .hover)
        XCTAssertFalse(state.isExpanded)
    }

    func test_returnCancelsDelayedCollapseAndClickKeepsOpen() {
        var state = NotchInteractionState()
        state.entered()
        state.hoverElapsed(mode: .hover)
        state.exited()
        state.entered()
        state.exitDelayElapsed()
        XCTAssertTrue(state.isExpanded)
        state.engage()
        state.exited()
        state.exitDelayElapsed()
        XCTAssertTrue(state.isExpanded)
        XCTAssertTrue(state.isEngaged)
    }

    func test_hoverPreviewClosesAfterLeaving() {
        var state = NotchInteractionState()
        state.entered()
        state.hoverElapsed(mode: .hover)
        XCTAssertTrue(state.isExpanded)
        state.exited()
        state.exitDelayElapsed()
        XCTAssertFalse(state.isExpanded)
    }

    func test_explicitCloseDoesNotReopenUnderStationaryPointer() {
        var state = NotchInteractionState()
        state.entered()
        state.engage()
        state.dismiss()
        state.hoverElapsed(mode: .hover)
        XCTAssertFalse(state.isExpanded)
        state.exited()
        state.entered()
        state.hoverElapsed(mode: .hover)
        XCTAssertTrue(state.isExpanded)
    }

    func test_switchToClickClosesPreviewButPreservesEngagedSession() {
        var state = NotchInteractionState()
        state.entered()
        state.hoverElapsed(mode: .hover)
        state.modeChanged(.click)
        XCTAssertFalse(state.isExpanded)
        state.engage()
        state.modeChanged(.click)
        XCTAssertTrue(state.isEngaged)
    }
}
