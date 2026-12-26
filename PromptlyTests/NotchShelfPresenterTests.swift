import AppKit
import GRDB
import XCTest
@testable import Promptly

/// Exercises the real presenter with in-process view callbacks and native controls.
/// No global input is injected and every database/defaults/window belongs to this test.
@MainActor
final class NotchShelfPresenterTests: XCTestCase {
    private var presenter: NotchShelfPresenter?
    private var model: LauncherViewModel?
    private var settings: AppSettings?
    private var defaults: UserDefaults?
    private var suiteName: String?

    override func tearDown() async throws {
        presenter?.hide()
        presenter = nil
        model?.cleanup()
        model = nil
        settings = nil
        if let suiteName { defaults?.removePersistentDomain(forName: suiteName) }
        defaults = nil
        suiteName = nil
    }

    func test_showUsesOneBoundedWindowAndReplacementClosesPreviousWindow() async throws {
        let first = try makePresenter()
        let screen = try XCTUnwrap(first.screen)
        let expected = NotchShelfGeometry(screen: screen)
        assertNativeFrame(first.frame, matches: expected.closedFrame, scale: screen.backingScaleFactor)
        XCTAssertFalse(first.canBecomeKey)
        XCTAssertTrue(first.isVisible)

        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        presenter?.show(onActivate: {})
        let second = try newPanel(excluding: before)
        XCTAssertFalse(first.isVisible)
        XCTAssertTrue(second.isVisible)
        assertNativeFrame(second.frame, matches: expected.closedFrame, scale: screen.backingScaleFactor)

        presenter?.hide()
        XCTAssertFalse(second.isVisible)
    }

    func test_closedEntryReachesBothEndsOfTheLastPointBelowTheCamera() async throws {
        let panel = try makePresenter(mode: .click)
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        _ = try isolatedHover(in: tracking)
        await waitUntil { self.entry(in: tracking) != nil }
        tracking.layoutSubtreeIfNeeded()
        let button = try XCTUnwrap(entry(in: tracking))
        XCTAssertEqual(button.bounds.size, panel.frame.size)
        for x in [CGFloat(1), panel.frame.width / 2, panel.frame.width - 1] {
            let point = tracking.convert(NSPoint(x: x, y: 0.5), from: nil)
            XCTAssertTrue(tracking.hitTest(point) === button)
        }
        XCTAssertFalse(panel.hasShadow)
    }

    func test_hoverExpandsWithoutKeyboardAndExitCollapses() async throws {
        let panel = try makePresenter()
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try isolatedHover(in: tracking)
        hover(true)

        await waitUntil { panel.frame.width == 440 }
        await waitUntil { panel.occlusionState.contains(.visible) }
        XCTAssertEqual(panel.frame.width, 440)
        XCTAssertEqual(panel.frame.maxY, closed.maxY, accuracy: 0.5)
        XCTAssertTrue(panel.isOnActiveSpace)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.isKeyWindow)

        hover(false)
        await waitUntil { panel.frame == closed }
        XCTAssertEqual(panel.frame, closed)
    }

    func test_explicitClickKeepsShelfOpenAfterPointerLeavesAndCloseSuppressesRehover() async throws {
        let panel = try makePresenter(mode: .click)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try isolatedHover(in: tracking)
        hover(true)
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)

        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.isKeyWindow)
        // The synthetic pointer timing below must not compete with the user's
        // real application switches. Native resign dispatch is tested separately.
        let dismiss = try XCTUnwrap(panel.onDismiss)
        panel.onDismiss = nil
        defer { panel.onDismiss = dismiss }
        await waitUntil { panel.frame.width == 440 }
        hover(false)
        await pause(650_000_000)
        XCTAssertEqual(panel.frame.width, 440)

        hover(true)
        dismiss()
        await waitUntil { panel.frame == closed }
        settings?.notchActivationMode = .hover
        presenter?.configurationChanged()
        await pause(650_000_000)
        XCTAssertEqual(panel.frame, closed, "Closing under the pointer must not immediately reopen the shelf")
        XCTAssertFalse(panel.canBecomeKey)

        hover(false)
        hover(true)
        await waitUntil { panel.frame.width == 440 }
        XCTAssertEqual(panel.frame.width, 440)
        XCTAssertFalse(panel.canBecomeKey)
    }

    func test_directOpenAndReopenGiveTypingFocusToSearchAfterTheControlsLoad() async throws {
        let panel = try makePresenter(mode: .click)
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        _ = try isolatedHover(in: tracking)
        let closed = panel.frame
        for _ in 0..<2 {
            await waitUntil { self.entry(in: tracking) != nil }
            try XCTUnwrap(entry(in: tracking)).performClick(nil)
            let dismiss = try XCTUnwrap(panel.onDismiss)
            panel.onDismiss = nil
            await waitUntil { self.model?.notchNavigation != nil && self.model?.isSearching == false }
            await waitUntil { (panel.firstResponder as? NSTextView)?.isFieldEditor == true }
            panel.onDismiss = dismiss
            dismiss()
            await waitUntil { panel.frame == closed }
        }
    }

    func test_switchingToClickCollapsesHoverPreviewImmediately() async throws {
        let panel = try makePresenter(delayedSearch: true)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try isolatedHover(in: tracking)
        hover(true)
        await waitUntil { panel.frame.width == 440 }

        settings?.notchActivationMode = .click
        presenter?.configurationChanged()
        await waitUntil { panel.frame == closed }
        await pause(350_000_000)
        XCTAssertEqual(panel.frame, closed)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(try XCTUnwrap(model).isSearching)
    }

    func test_hideCancelsPendingHoverAndRemovesNativeWindow() async throws {
        let panel = try makePresenter()
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try isolatedHover(in: tracking)
        hover(true)
        presenter?.hide()

        await pause(650_000_000)

        XCTAssertFalse(panel.isVisible)
        XCTAssertFalse(try XCTUnwrap(model).isSearching)
    }

    func test_hoverExitCancelsSearchForTheClosedShelf() async throws {
        let panel = try makePresenter(delayedSearch: true)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try isolatedHover(in: tracking)
        hover(true)
        // The first GRDB callback starts the search asynchronously after
        // the panel reaches its full size. Wait for the action under test.
        await waitUntil { panel.frame.width == 440 && self.model?.isSearching == true }
        XCTAssertTrue(try XCTUnwrap(model).isSearching)

        hover(false)
        await waitUntil { panel.frame == closed }

        XCTAssertFalse(try XCTUnwrap(model).isSearching, "Closed shelf must cancel work for its removed content")
    }

    func test_nativeResignKeyDispatchCollapsesEngagedShelf() async throws {
        let panel = try makePresenter(mode: .click)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        _ = try isolatedHover(in: tracking)
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.isKeyWindow)
        let dismiss = try XCTUnwrap(panel.onDismiss)
        var resignCalls = 0
        panel.onDismiss = { resignCalls += 1; dismiss() }

        panel.resignKey()

        XCTAssertGreaterThan(resignCalls, 0)
        await waitUntil { panel.frame == closed }
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(try XCTUnwrap(model).isSearching)
    }
}

extension NotchShelfPresenterTests {
    func test_reducedMotionNeverLeavesAnInvisibleExpandedWindow() async throws {
        let panel = try makePresenter(mode: .click, reduceMotion: true)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        _ = try isolatedHover(in: tracking)
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)
        XCTAssertNil(tracking.layer?.mask)
        XCTAssertEqual(panel.frame.width, 440)
        XCTAssertTrue(panel.hasShadow)
        panel.onKey?(53, false)
        XCTAssertEqual(panel.frame, closed)
        XCTAssertNil(tracking.layer?.mask)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func test_pasteReleasesKeyboardImmediatelyEvenDuringReveal() async throws {
        let panel = try makePresenter(mode: .click)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        _ = try isolatedHover(in: tracking)
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)
        XCTAssertNotNil(tracking.layer?.mask)
        XCTAssertTrue(panel.isKeyWindow)
        // This is the synchronous callback the paste service runs before posting input.
        try XCTUnwrap(model).dismiss()
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertNil(tracking.layer?.mask)
        XCTAssertEqual(panel.frame, closed)
        await pause(360_000_000)
        XCTAssertFalse(panel.hasShadow)
        XCTAssertEqual(panel.frame, closed)
    }

    func test_livePresenterPicksUpDisabledThenCustomMotionWithoutRestarting() async throws {
        let panel = try makePresenter(mode: .click)
        let settings = try XCTUnwrap(settings)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        _ = try isolatedHover(in: tracking)
        settings.notchMotion.preset = .off
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)
        XCTAssertEqual(panel.frame.width, 440)
        XCTAssertNil(tracking.layer?.mask)
        panel.onKey?(53, false)
        XCTAssertEqual(panel.frame, closed)

        settings.notchMotion.tune(\.opening, value: 525)
        settings.notchMotion.tune(\.closing, value: 285)
        settings.notchMotion.tune(\.elasticity, value: 65)
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)
        // The duration assertion needs a *full* reveal before Escape. An
        // unrelated app taking focus would otherwise start a shorter fold.
        // Native resignKey dispatch is covered independently.
        let dismiss = try XCTUnwrap(panel.onDismiss)
        panel.onDismiss = nil
        defer { panel.onDismiss = dismiss }
        let open = try XCTUnwrap(tracking.layer?.mask?.animation(forKey: "shelf.aperture") as? CAKeyframeAnimation)
        XCTAssertEqual(open.duration, 0.525, accuracy: 0.0001)
        let heights = try XCTUnwrap(open.values as? [CGPath]).map { $0.boundingBoxOfPath.height }
        XCTAssertTrue(zip(heights, heights.dropFirst()).contains { $0 > $1 })
        await waitUntil { panel.hasShadow && tracking.layer?.mask == nil }
        XCTAssertEqual(panel.frame.width, 440)
        panel.onKey?(53, false)
        let close = try XCTUnwrap(tracking.layer?.mask?.animation(forKey: "shelf.aperture"))
        XCTAssertEqual(close.duration, 0.285, accuracy: 0.0001)
        await waitUntil { panel.frame == closed }
    }

    func test_liveMaskAdvancesFromTheTopAndIsRemovedAtBothEnds() async throws {
        let panel = try makePresenter()
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try isolatedHover(in: tracking)
        hover(true)
        await waitUntil { tracking.layer?.mask is CAShapeLayer }
        let surface = try XCTUnwrap(tracking.layer)
        let mask = try XCTUnwrap(surface.mask as? CAShapeLayer)
        XCTAssertEqual(mask.bounds.size, panel.frame.size)
        XCTAssertEqual(mask.path?.boundingBoxOfPath.size, closed.size)
        let editor = try XCTUnwrap(tracking.subviews.compactMap { $0 as? NotchShelfHostingView }.first)
        let layer = try XCTUnwrap(editor.layer)
        XCTAssertNotNil(layer.animation(forKey: "shelf.text"))
        XCTAssertNotNil(layer.animation(forKey: "shelf.lift"))
        var steps: [CGRect] = []
        let deadline = ContinuousClock.now + .seconds(2)
        while surface.mask != nil, ContinuousClock.now < deadline {
            if let frame = mask.presentation()?.path?.boundingBoxOfPath,
               frame.height > closed.height, frame.height < panel.frame.height {
                steps.append(frame)
                if surface.isGeometryFlipped {
                    XCTAssertEqual(frame.minY, 0, accuracy: 0.5)
                } else {
                    XCTAssertEqual(frame.maxY, panel.frame.height, accuracy: 0.5)
                }
            }
            await pause(8_000_000)
        }
        XCTAssertGreaterThan(steps.count, 2, "The actual panel must show intermediate shapes")
        XCTAssertNil(surface.mask)
        XCTAssertNil(layer.animation(forKey: "shelf.text"))
        XCTAssertNil(layer.animation(forKey: "shelf.lift"))
        XCTAssertTrue(panel.hasShadow)
        XCTAssertEqual(panel.frame.maxY, closed.maxY, accuracy: 0.5)
        hover(false)
        await waitUntil { surface.mask != nil }
        await waitUntil { panel.frame == closed }
        XCTAssertNil(surface.mask)
        XCTAssertFalse(panel.hasShadow)
        XCTAssertFalse(panel.acceptsMouseMovedEvents)
    }

    func test_reenterDuringCloseContinuesFromTheVisibleSize() async throws {
        let panel = try makePresenter()
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try isolatedHover(in: tracking)
        hover(true)
        await waitUntil { panel.hasShadow && tracking.layer?.mask == nil }
        hover(false)
        await waitUntil { tracking.layer?.mask != nil }
        await pause(48_000_000)
        let mask = try XCTUnwrap(tracking.layer?.mask as? CAShapeLayer)
        let previous = try XCTUnwrap(mask.presentation()?.path?.boundingBoxOfPath)
        hover(true)
        let reversed = try XCTUnwrap(tracking.layer?.mask as? CAShapeLayer)
        let first = try XCTUnwrap(reversed.path?.boundingBoxOfPath)
        XCTAssertEqual(first.height, previous.height, accuracy: 5)
        XCTAssertGreaterThan(first.height, closed.height)
        await waitUntil { tracking.layer?.mask == nil }
        await pause(150_000_000)
        XCTAssertEqual(panel.frame.width, 440)
        XCTAssertFalse(panel.canBecomeKey)
        hover(false)
        await waitUntil { panel.frame == closed }
    }

    func test_escapeDuringRevealCancelsOpeningAndHideCancelsAnyCompletion() async throws {
        let panel = try makePresenter(mode: .click)
        let closed = panel.frame
        let tracking = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        _ = try isolatedHover(in: tracking)
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)
        XCTAssertNotNil(tracking.layer?.mask)
        await pause(60_000_000)
        panel.onKey?(53, false)
        await waitUntil { panel.frame == closed }
        await pause(320_000_000)
        XCTAssertFalse(panel.hasShadow)
        XCTAssertNil(tracking.layer?.mask)
        await waitUntil { self.entry(in: tracking) != nil }
        try XCTUnwrap(entry(in: tracking)).performClick(nil)
        presenter?.hide()
        await pause(400_000_000)
        XCTAssertNil(tracking.layer?.mask)
        XCTAssertFalse(panel.isVisible)
        XCTAssertFalse(panel.hasShadow)
    }

    private func makePresenter(
        mode: NotchActivationMode = .hover,
        delayedSearch: Bool = false,
        reduceMotion: Bool = false
    ) throws -> NotchShelfWindow {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let name = "NotchShelfPresenterTests.\(UUID().uuidString)"
        suiteName = name
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        self.defaults = defaults
        let settings = AppSettings(userDefaults: defaults)
        settings.notchActivationMode = mode
        self.settings = settings
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database),
            settings: settings,
            searchAction: { _ in
                if delayedSearch { try await Task.sleep(nanoseconds: 5_000_000_000) }
                return []
            }
        )
        self.model = model
        let presenter = NotchShelfPresenter(viewModel: model, settings: settings, reduceMotion: { reduceMotion })
        self.presenter = presenter
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        presenter.show(onActivate: {})
        return try newPanel(excluding: before)
    }

    private func newPanel(excluding previous: Set<ObjectIdentifier>) throws -> NotchShelfWindow {
        try XCTUnwrap(NSApp.windows.compactMap { $0 as? NotchShelfWindow }
            .first { !previous.contains(ObjectIdentifier($0)) })
    }

    private func isolatedHover(in tracking: NotchTrackingView) throws -> (Bool) -> Void {
        let callback = try XCTUnwrap(tracking.onHover)
        // Manual pointer transitions are one input source; ambient hardware
        // tracking events must not overwrite them during an animation.
        tracking.onHover = nil
        return callback
    }

    private func assertNativeFrame(_ actual: CGRect, matches expected: CGRect, scale: CGFloat) {
        XCTAssertEqual(actual.size, expected.size)
        XCTAssertEqual(actual.maxY, expected.maxY)
        // AppKit rounds centered half-point origins to the native backing grid.
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1 / scale)
    }

    private func entry(in view: NSView) -> NotchEntryControl? {
        if let entry = view as? NotchEntryControl { return entry }
        return view.subviews.lazy.compactMap { self.entry(in: $0) }.first
    }

    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { await pause(20_000_000) }
        XCTAssertTrue(condition(), "Native shelf did not reach the expected state before timeout")
    }

    private func pause(_ nanoseconds: UInt64) async {
        try? await Task.sleep(nanoseconds: nanoseconds)
    }
}
