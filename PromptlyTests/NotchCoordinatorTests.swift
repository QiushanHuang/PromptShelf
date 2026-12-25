import XCTest
@testable import Promptly

@MainActor
final class NotchCoordinatorTests: XCTestCase {
    func test_startDisplaysOneEntryAndClickOpensSharedLauncher() {
        let presenter = EntryPresenterSpy()
        var activations = 0
        let coordinator = NotchCoordinator(onActivate: { activations += 1 }, presenter: presenter)

        coordinator.start()
        coordinator.start()
        presenter.action?()

        XCTAssertEqual(presenter.shows, 1)
        XCTAssertEqual(activations, 1)
    }

    func test_disabledStartupDoesNotDisplayUntilEnabled() {
        let presenter = EntryPresenterSpy()
        let coordinator = NotchCoordinator(onActivate: { }, presenter: presenter)

        coordinator.setEnabled(false)
        coordinator.start()
        XCTAssertEqual(presenter.shows, 0)
        coordinator.setEnabled(true)
        XCTAssertEqual(presenter.shows, 1)
        coordinator.setEnabled(true)
        XCTAssertEqual(presenter.shows, 1)
    }

    func test_stopHidesEntryAndIgnoresQueuedClickUntilRestart() {
        let presenter = EntryPresenterSpy()
        var activations = 0
        let coordinator = NotchCoordinator(onActivate: { activations += 1 }, presenter: presenter)
        coordinator.start()
        let staleClick = presenter.action
        coordinator.stop()
        staleClick?()
        XCTAssertEqual(presenter.hides, 1)
        XCTAssertEqual(activations, 0)
        coordinator.setEnabled(true)
        XCTAssertEqual(presenter.shows, 1)
        coordinator.start()
        staleClick?()
        XCTAssertEqual(activations, 0, "A previous entry cannot activate a new session")
        presenter.action?()
        XCTAssertEqual(activations, 1)
    }

    func test_disablingHidesEntryAndCancelsItsClick() {
        let presenter = EntryPresenterSpy()
        var activations = 0
        let coordinator = NotchCoordinator(onActivate: { activations += 1 }, presenter: presenter)
        coordinator.start()
        coordinator.setEnabled(false)
        presenter.action?()
        XCTAssertEqual(presenter.hides, 1)
        XCTAssertEqual(activations, 0)
    }
}

@MainActor
private final class EntryPresenterSpy: NotchEntryPresenting {
    var shows = 0
    var hides = 0
    var action: (() -> Void)?

    func show(onActivate: @escaping () -> Void) {
        shows += 1
        action = onActivate
    }

    func hide() { hides += 1 }
}
