import AppKit
import XCTest
import GRDB
@testable import Promptly

@MainActor
final class LauncherCoordinatorTests: XCTestCase {
    private var db: DatabaseQueue?
    private var searchEngine: SearchEngine?
    private var promptRepo: PromptRepository?

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        searchEngine = SearchEngine(dbWriter: db)
        promptRepo = PromptRepository(dbWriter: db)
    }

    override func tearDown() async throws {
        db = nil
        searchEngine = nil
        promptRepo = nil
    }

    func test_toggle_whenWindowHidden_showsWindow() throws {
        let window = MockLauncherWindow()
        let sut = try makeSUT(windowFactory: { _ in window })

        sut.toggle()

        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.orderFrontRegardlessCallCount, 1)
        XCTAssertEqual(window.makeKeyCallCount, 1)
    }

    func test_toggle_whenWindowVisible_hidesWindow() throws {
        let window = MockLauncherWindow()
        let sut = try makeSUT(windowFactory: { _ in window })
        sut.show()

        sut.toggle()

        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(window.orderOutCallCount, 1)
    }

    func test_toggle_whenOrderedButOccluded_showsInsteadOfHiding() throws {
        let window = MockLauncherWindow()
        let sut = try makeSUT(windowFactory: { _ in window })
        sut.show()
        window.isOccluded = true

        sut.toggle()

        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.orderFrontRegardlessCallCount, 2)
        XCTAssertEqual(window.orderOutCallCount, 0)
    }

    func test_toggle_whenOrderedOnAnotherSpace_showsInsteadOfHiding() throws {
        let window = MockLauncherWindow()
        let sut = try makeSUT(windowFactory: { _ in window })
        sut.show()
        window.isOnActiveSpace = false

        sut.toggle()

        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.orderFrontRegardlessCallCount, 2)
        XCTAssertEqual(window.orderOutCallCount, 0)
    }

    func test_showBelowNotchClearsBothTheMenuBarAndTheCompactEntry() throws {
        for screen in NSScreen.screens {
            let window = MockLauncherWindow()
            let sut = LauncherCoordinator(windowFactory: { _ in window }, activeScreenProvider: { screen })
            sut.configure(
                searchEngine: try XCTUnwrap(searchEngine),
                promptRepo: try XCTUnwrap(promptRepo),
                settings: AppSettings()
            )
            defer { sut.cleanup() }
            sut.showBelowNotch()
            let safeFrame = screen.visibleFrame
            let edge = min(safeFrame.maxY, NotchShelfGeometry(screen: screen).closedFrame.minY)
            XCTAssertEqual(window.frame.midX, safeFrame.midX)
            XCTAssertEqual(window.frame.minY, max(safeFrame.minY, edge - window.frame.height - 12))
        }
    }

    func test_show_preparesPresentationBeforeOrderingWindow() throws {
        let window = MockLauncherWindow()
        let sut = try makeSUT(windowFactory: { _ in window })

        sut.show()

        XCTAssertEqual(window.presentationCalls, ["prepare", "orderFront", "makeKey"])
    }

    func test_resigningKeyOrdersOutSoNextToggleReopens() throws {
        let window = MockLauncherWindow()
        let sut = try makeSUT(windowFactory: { _ in window })
        sut.show()

        XCTAssertNotNil(window.onResignKey)
        window.onResignKey?()
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(window.orderOutCallCount, 1)

        sut.toggle()
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.orderFrontRegardlessCallCount, 2)
    }

    func test_cleanup_ordersOutWindowAndReleasesIt() throws {
        let firstWindow = MockLauncherWindow()
        let secondWindow = MockLauncherWindow()
        var factoryCallCount = 0

        let sut = try makeSUT(windowFactory: { _ in
            defer { factoryCallCount += 1 }
            return factoryCallCount == 0 ? firstWindow : secondWindow
        })

        sut.show()
        sut.cleanup()
        sut.show()

        XCTAssertEqual(factoryCallCount, 2)
        XCTAssertEqual(firstWindow.orderOutCallCount, 1)
        XCTAssertNil(firstWindow.contentView)
        XCTAssertEqual(secondWindow.orderFrontRegardlessCallCount, 1)
    }

    func test_show_wiresWindowCallbacks_andEscapeHidesWindow() throws {
        let window = MockLauncherWindow()
        let sut = try makeSUT(windowFactory: { _ in window })

        sut.show()

        XCTAssertNotNil(window.onEscape)
        XCTAssertNotNil(window.onArrowUp)
        XCTAssertNotNil(window.onArrowDown)
        XCTAssertNotNil(window.onCommandE)
        XCTAssertNotNil(window.onShiftReturn)

        window.onEscape?()

        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(window.orderOutCallCount, 1)
    }

    func test_show_passesConfiguredSettingsToLauncherViewModelFactory() throws {
        let suiteName = "LauncherCoordinatorSettings-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "dismissAfterCopy")
        let standardDismissAfterCopy = UserDefaults.standard.object(forKey: "dismissAfterCopy") as? Bool
        let settings = AppSettings(userDefaults: defaults)
        var receivedSettings: AppSettings?
        let sut = LauncherCoordinator(
            windowFactory: { _ in MockLauncherWindow() },
            activeScreenProvider: { nil },
            promptEditorOpener: { _ in },
            viewModelFactory: { searchEngine, promptRepo, configuredSettings in
                receivedSettings = configuredSettings
                return LauncherViewModel(
                    searchEngine: searchEngine,
                    promptRepo: promptRepo,
                    settings: configuredSettings
                )
            }
        )
        sut.configure(
            searchEngine: try XCTUnwrap(searchEngine),
            promptRepo: try XCTUnwrap(promptRepo),
            settings: settings
        )

        sut.show()

        XCTAssertTrue(receivedSettings === settings)
        XCTAssertFalse(defaults.bool(forKey: "dismissAfterCopy"))
        XCTAssertEqual(UserDefaults.standard.object(forKey: "dismissAfterCopy") as? Bool, standardDismissAfterCopy)
    }

    private func makeSUT(
        windowFactory: @escaping LauncherCoordinator.LauncherWindowFactory
    ) throws -> LauncherCoordinator {
        let sut = LauncherCoordinator(
            windowFactory: windowFactory,
            activeScreenProvider: { nil },
            promptEditorOpener: { _ in }
        )
        sut.configure(
            searchEngine: try XCTUnwrap(searchEngine),
            promptRepo: try XCTUnwrap(promptRepo),
            settings: AppSettings()
        )
        return sut
    }
}

@MainActor
private final class MockLauncherWindow: LauncherWindowing {
    var isVisible = false
    var isOnActiveSpace = true
    var isOccluded = false
    var frame = NSRect(x: 0, y: 0, width: 640, height: 420)
    var contentView: NSView? = NSView()

    var onEscape: (() -> Void)?
    var onArrowUp: (() -> Void)?
    var onArrowDown: (() -> Void)?
    var onCommandE: (() -> Void)?
    var onShiftReturn: (() -> Void)?
    var onResignKey: (() -> Void)?

    private(set) var orderFrontRegardlessCallCount = 0
    private(set) var makeKeyCallCount = 0
    private(set) var orderOutCallCount = 0
    private(set) var presentationCalls: [String] = []

    func prepareForPresentation() {
        presentationCalls.append("prepare")
    }

    func orderFrontRegardless() {
        presentationCalls.append("orderFront")
        orderFrontRegardlessCallCount += 1
        isVisible = true
    }

    func makeKey() {
        presentationCalls.append("makeKey")
        makeKeyCallCount += 1
    }

    func orderOut(_ sender: Any?) {
        _ = sender
        orderOutCallCount += 1
        isVisible = false
    }

    func setFrameOrigin(_ point: CGPoint) {
        frame.origin = point
    }
}
