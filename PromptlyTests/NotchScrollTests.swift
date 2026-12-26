import AppKit
import GRDB
import XCTest
@testable import Promptly

/// Exercises the scroll responder chain inside a test-owned window.
/// No event is posted to the system and no real cursor movement is needed.
@MainActor
final class NotchScrollTests: XCTestCase {
    private let suite = "NotchScrollTests." + UUID().uuidString
    private var model: LauncherViewModel?
    private var presenter: NotchShelfPresenter?
    private var board: NSPasteboard?

    override func tearDown() async throws {
        presenter?.hide()
        presenter = nil
        model?.cleanup()
        model = nil
        board?.releaseGlobally()
        board = nil
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func test_wheelOverFirstResultWhileHovering() async throws {
        let (panel, list) = try await openShelf()
        let point = list.convert(CGPoint(x: 120, y: 46), to: nil)
        try await checkScroll(panel, list: list, at: point)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func test_windowServerTargetsTheWholeHoverListEvenBetweenTextAndButtons() async throws {
        let (panel, list) = try await openShelf(topics: true)
        try await Task.sleep(for: .milliseconds(125))
        XCTAssertFalse(panel.isKeyWindow)
        for y in [14, 49, 82, 112] {
            let point = CGPoint(x: panel.frame.midX, y: panel.frame.maxY - CGFloat(y))
            XCTAssertEqual(NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0), panel.windowNumber)
        }
        checkSystemHitGrid(panel, content: list)
        let row = try XCTUnwrap(descendants(list).compactMap { $0 as? NotchPreviewAnchor.RowTrackingView }
            .first { !$0.visibleRect.isEmpty })
        row.enterRow()
        await settle { panel.childWindows?.contains { $0 is NotchPreviewPanel } == true }
        try await Task.sleep(for: .milliseconds(160))
        checkSystemHitGrid(panel, content: list)
        let preview = try XCTUnwrap(panel.childWindows?.compactMap { $0 as? NotchPreviewPanel }.first)
        checkSystemHitGrid(preview, content: try XCTUnwrap(verticalScroll(in: preview)))
        for surface in [panel as NSWindow, preview] {
            let outside = CGPoint(x: surface.frame.minX + 1, y: surface.frame.minY + 1)
            XCTAssertNotEqual(NSWindow.windowNumber(at: outside, belowWindowWithWindowNumber: 0), surface.windowNumber)
        }
    }

    private func checkSystemHitGrid(_ panel: NSWindow, content: NSView) {
        let frame = panel.convertToScreen(content.convert(content.bounds, to: nil))
        var missed = 0
        var total = 0
        for y in stride(from: frame.maxY - 10, to: frame.minY + 10, by: -16) {
            for x in stride(from: frame.minX + 15, to: frame.maxX - 15, by: 12) {
                let point = CGPoint(x: x, y: y)
                let target = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
                total += 1
                if target != panel.windowNumber { missed += 1 }
            }
        }
        XCTAssertGreaterThan(total, 100)
        XCTAssertEqual(missed, 0, "WindowServer would route \(missed) of \(total) scroll targets to another window")
    }

    func test_trackpadOverResultWhileHovering() async throws {
        let (panel, list) = try await openShelf()
        let point = list.convert(CGPoint(x: 120, y: 46), to: nil)
        try await checkScroll(panel, list: list, at: point, precise: true)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func test_wheelWherePointerOpenedTheNotch() async throws {
        let (panel, list) = try await openShelf()
        try await checkScroll(panel, list: list, at: CGPoint(x: 220, y: panel.frame.height - 2))
    }

    func test_wheelOverCategoryControls() async throws {
        let (panel, list) = try await openShelf()
        try await checkScroll(panel, list: list, at: CGPoint(x: 64, y: 219))
    }

    func test_trackpadScrollStartingAtTheCameraIsContinuousAndDoesNotTakeFocus() async throws {
        let (panel, list) = try await openShelf()
        let initial = model?.selectedResultId
        let point = CGPoint(x: panel.frame.width / 2, y: panel.frame.height - 6)
        // Match the device cadence. AppKit uses the event timestamps to
        // estimate velocity and may keep scrolling after the fingers lift.
        for (phase, delta, expected) in [(NSEvent.Phase.began, 0, 0), (.changed, -28, 28), (.changed, -30, 58)] {
            let sample = touch(in: panel, point: point, phase: phase, dy: CGFloat(delta))
            panel.sendEvent(sample)
            try await Task.sleep(for: .milliseconds(16))
            XCTAssertEqual(list.documentVisibleRect.minY, CGFloat(expected), accuracy: 1)
        }
        panel.sendEvent(touch(in: panel, point: point, phase: .ended))
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertGreaterThanOrEqual(list.documentVisibleRect.minY, 57)
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertEqual(model?.selectedResultId, initial)
    }

    func test_verticalScrollOverTopicsMovesResultsButHorizontalScrollStillMovesTopics() async throws {
        let (panel, list) = try await openShelf(topics: true)
        let root = try XCTUnwrap(panel.contentView)
        let strip = try XCTUnwrap(descendants(root).compactMap { $0 as? NSScrollView }.first {
            ($0.documentView?.frame.width ?? 0) > $0.documentVisibleRect.width + 100
        })
        let point = strip.convert(CGPoint(x: 70, y: strip.bounds.midY), to: nil)
        try await checkScroll(panel, list: list, at: point, precise: true)
        XCTAssertEqual(strip.documentVisibleRect.minX, 0, accuracy: 1)
        let y = list.documentVisibleRect.minY
        panel.sendEvent(touch(in: panel, point: point, phase: .began))
        try await Task.sleep(for: .milliseconds(16))
        panel.sendEvent(touch(in: panel, point: point, phase: .changed, dx: -65, dy: -1))
        try await Task.sleep(for: .milliseconds(30))
        panel.sendEvent(touch(in: panel, point: point, phase: .ended))
        try await Task.sleep(for: .milliseconds(90))
        XCTAssertGreaterThan(strip.documentVisibleRect.minX, 10)
        XCTAssertEqual(list.documentVisibleRect.minY, y, accuracy: 1)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func test_newResultsAfterEmptyFilterRegainScrollAndCanReturnToTop() async throws {
        let (panel, _) = try await openShelf()
        let model = try XCTUnwrap(model)
        model.selectNotchScope(.pinned)
        await settle { self.verticalScroll(in: panel) == nil }
        model.selectNotchScope(.all)
        await settle { self.verticalScroll(in: panel) != nil }
        let list = try XCTUnwrap(verticalScroll(in: panel))
        let point = NSPoint(x: 220, y: panel.frame.height - 4)
        try await checkScroll(panel, list: list, at: point, precise: true)
        panel.sendEvent(touch(in: panel, point: point, phase: [], dy: 60))
        await settle { list.documentVisibleRect.minY < 1 }
    }

    private func touch(
        in panel: NSWindow, point: NSPoint, phase: NSEvent.Phase, dx: CGFloat = 0, dy: CGFloat = 0
    ) -> ScrollSample {
        let sample = ScrollSample()
        sample.destination = panel
        sample.point = point
        sample.precise = true
        sample.horizontal = dx
        sample.vertical = dy
        sample.samplePhase = phase
        return sample
    }

    func test_previewDoesNotStealScrollOnAnUnderlyingResult() async throws {
        let (panel, list) = try await openShelf()
        let row = try XCTUnwrap(descendants(list).compactMap { $0 as? NotchPreviewAnchor.RowTrackingView }
            .first { !$0.visibleRect.isEmpty })
        row.enterRow()
        await settle { panel.childWindows?.contains { $0 is NotchPreviewPanel } == true }
        let preview = try XCTUnwrap(panel.childWindows?.compactMap { $0 as? NotchPreviewPanel }.first)
        let text = try XCTUnwrap(verticalScroll(in: preview))
        let location = row.convert(CGPoint(x: row.visibleRect.midX, y: row.visibleRect.midY), to: nil)
        try await checkScroll(panel, list: list, at: location, precise: true)
        XCTAssertEqual(text.documentVisibleRect.minY, 0, accuracy: 1)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func test_trackpadOverSearchFieldWhileEngaged() async throws {
        let (panel, list) = try await openShelf(click: true)
        try await checkScroll(panel, list: list, at: CGPoint(x: 125, y: 258), precise: true)
        XCTAssertTrue(panel.firstResponder is NSTextView)
    }

    func test_previewWheelOverLongText() async throws {
        let (panel, list) = try await openShelf()
        let row = try XCTUnwrap(descendants(list).compactMap { $0 as? NotchPreviewAnchor.RowTrackingView }
            .first { !$0.visibleRect.isEmpty })
        row.enterRow()
        await settle { panel.childWindows?.contains { $0 is NotchPreviewPanel } == true }
        let preview = try XCTUnwrap(panel.childWindows?.compactMap { $0 as? NotchPreviewPanel }.first)
        let scroll = try XCTUnwrap(verticalScroll(in: preview))
        let point = scroll.convert(CGPoint(x: 80, y: 90), to: nil)
        try await checkScroll(preview, list: scroll, at: point)
        XCTAssertEqual(list.documentVisibleRect.minY, 0, accuracy: 1)
    }

    private func checkScroll(
        _ panel: NSWindow,
        list: NSScrollView,
        at point: CGPoint,
        precise: Bool = false
    ) async throws {
        let previous = list.documentVisibleRect.minY
        let selected = model?.selectedResultId
        let event = ScrollSample()
        event.destination = panel
        event.point = point
        event.precise = precise
        event.vertical = precise ? -60 : -3
        panel.sendEvent(event)
        try await Task.sleep(for: .milliseconds(280))
        XCTAssertGreaterThan(list.documentVisibleRect.minY, previous + 1)
        if precise { XCTAssertEqual(list.documentVisibleRect.minY, previous + 60, accuracy: 1) }
        XCTAssertNil(board?.string(forType: .string))
        XCTAssertEqual(model?.selectedResultId, selected)
        XCTAssertTrue(panel.isVisible)
    }

    private func addTopics(to database: DatabaseQueue) async throws {
        try await database.write { db in
            var root = Folder(id: "common", name: "常用指令")
            try root.insert(db)
            for index in 0..<16 {
                var child = Folder(id: "topic-\(index)", name: "分类 \(index)", parentId: "common")
                try child.insert(db)
            }
        }
    }

    private func openShelf(click: Bool = false, topics: Bool = false) async throws -> (NotchShelfWindow, NSScrollView) {
        let database = try TestDatabaseHelper.makeTestDatabase()
        if topics { try await addTopics(to: database) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let settings = AppSettings(userDefaults: defaults)
        settings.notchActivationMode = click ? .click : .hover
        let text = String(repeating: "A line of text for the preview.\n", count: 80)
        let entries = (0..<45).map { index in
            let prompt = Prompt(
                id: "item-\(index)",
                name: "Sample \(index)",
                content: index == 6 ? "One short line" : text,
                folderId: topics ? "topic-0" : nil
            )
            return SearchResult(prompt: prompt, rank: 0, folderPath: nil)
        }
        let pasteboard = NSPasteboard.withUniqueName()
        board = pasteboard
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database),
            settings: settings,
            clipboard: ClipboardManager(pasteboard: pasteboard),
            clipboardHistory: ClipboardHistory(),
            searchAction: { _ in entries }
        )
        self.model = model
        let presenter = NotchShelfPresenter(viewModel: model, settings: settings)
        self.presenter = presenter
        let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
        presenter.show(onActivate: {})
        let panel = try XCTUnwrap(NSApp.windows.compactMap { $0 as? NotchShelfWindow }
            .first { !existing.contains(ObjectIdentifier($0)) })
        let root = try XCTUnwrap(panel.contentView as? NotchTrackingView)
        let hover = try XCTUnwrap(root.onHover)
        root.onHover = nil
        if click {
            panel.onDismiss = nil
            await settle { self.descendants(root).contains { $0 is NotchEntryControl } }
            try XCTUnwrap(descendants(root).compactMap { $0 as? NotchEntryControl }.first).performClick(nil)
        } else {
            hover(true)
        }
        await settle { panel.hasShadow && self.verticalScroll(in: panel) != nil }
        let list = try XCTUnwrap(verticalScroll(in: panel))
        XCTAssertEqual(model.visibleResults.count, 45)
        return (panel, list)
    }

    private func verticalScroll(in panel: NSWindow) -> NSScrollView? {
        guard let root = panel.contentView else { return nil }
        root.layoutSubtreeIfNeeded()
        return descendants(root).compactMap { $0 as? NSScrollView }.first {
            ($0.documentView?.frame.height ?? 0) > $0.documentVisibleRect.height + 50
        }
    }

    private func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants($0) }
    }

    private func settle(_ predicate: () -> Bool) async {
        let limit = ContinuousClock.now + .seconds(3)
        while !predicate(), ContinuousClock.now < limit { try? await Task.sleep(for: .milliseconds(15)) }
        XCTAssertTrue(predicate())
    }
}

extension NotchScrollTests {
    func test_leavingOrFilteringDuringScrollDoesNotResurrectOldPreview() async throws {
        let (panel, list) = try await openShelf()
        let preview = try XCTUnwrap(panel.rowPreview)
        let point = list.convert(CGPoint(x: 115, y: 46), to: nil)
        let first = try XCTUnwrap(row(at: point, in: list))
        first.enterRow()
        await settle { preview.displayedID != nil }
        panel.sendEvent(touch(in: panel, point: point, phase: [], dy: -32))
        preview.leaveShelf()
        try await Task.sleep(for: .milliseconds(175))
        XCTAssertNil(preview.displayedID)
        XCTAssertFalse(preview.panel?.isVisible ?? false)
        panel.sendEvent(touch(in: panel, point: point, phase: [], dy: -32))
        model?.selectNotchScope(.pinned)
        await settle { self.verticalScroll(in: panel) == nil }
        try await Task.sleep(for: .milliseconds(170))
        XCTAssertNil(preview.displayedID)
        XCTAssertFalse(preview.panel?.isVisible ?? false)
    }

    func test_shortListsDoNotBlinkThePreviewWhenScrollHasNoTravel() async throws {
        let (panel, _) = try await openShelf()
        let model = try XCTUnwrap(model)
        model.results = Array(model.results.prefix(1))
        await settle { self.verticalScroll(in: panel) == nil }
        let preview = try XCTUnwrap(panel.rowPreview)
        let content = try XCTUnwrap(panel.contentView)
        let anchor = try XCTUnwrap(descendants(content).compactMap { $0 as? NotchPreviewAnchor.RowTrackingView }
            .first { !$0.visibleRect.isEmpty })
        anchor.enterRow()
        await settle { preview.displayedID != nil }
        let point = anchor.convert(CGPoint(x: 60, y: 15), to: nil)
        panel.sendEvent(touch(in: panel, point: point, phase: [], dy: -20))
        XCTAssertTrue(preview.panel?.isVisible == true)
        XCTAssertEqual(preview.displayedID, "item-0")
    }

    func test_onlyOneRowOwnsTheHoverRegionUnderAStationaryPointer() async throws {
        let (_, list) = try await openShelf()
        let point = list.convert(CGPoint(x: 105, y: 46), to: nil)
        let tracking = descendants(list).compactMap { $0 as? NotchPreviewAnchor.RowTrackingView }
        let active = tracking.filter { $0.visibleRect.contains($0.convert(point, from: nil)) }
        XCTAssertEqual(active.count, 1, "Active tracking rectangles must not spill onto neighboring rows")
        let match = try XCTUnwrap(row(at: point, in: list))
        XCTAssertTrue(active.first === match)
        XCTAssertLessThanOrEqual(match.visibleRect.height, match.bounds.height + 0.5)
    }

    func test_scrollingDefersPreviewUntilTheLastRowIncludingWhenThePointerStaysStill() async throws {
        let (panel, list) = try await openShelf()
        // This test owns a stationary synthetic pointer. A hardware movement
        // during the quiet interval would deliberately retarget the preview.
        panel.acceptsMouseMovedEvents = false
        let point = list.convert(CGPoint(x: 105, y: 46), to: nil)
        let initial = try XCTUnwrap(row(at: point, in: list))
        initial.enterRow()
        await settle { panel.childWindows?.contains { $0 is NotchPreviewPanel } == true }
        let preview = try XCTUnwrap(panel.childWindows?.compactMap { $0 as? NotchPreviewPanel }.first)
        XCTAssertEqual(preview.frame.height, 400, accuracy: 1)
        var visibleDuringScroll = 0
        for index in 1...5 {
            panel.sendEvent(touch(in: panel, point: point, phase: [], dy: -32))
            try await Task.sleep(for: .milliseconds(18))
            // Tracking areas can enter and leave as the document moves.
            // The last row may never receive a mouseMoved event.
            if index < 5 { row(at: point, in: list)?.enterRow() }
            try await Task.sleep(for: .milliseconds(34))
            if preview.isVisible { visibleDuringScroll += 1 }
        }
        XCTAssertEqual(visibleDuringScroll, 0, "Do not remeasure and resize a child window for each passing row")
        await settle { preview.isVisible }
        XCTAssertEqual(panel.rowPreview?.displayedID, "item-6")
        XCTAssertLessThan(preview.frame.height, 150)
        XCTAssertEqual(list.documentVisibleRect.minY, 160, accuracy: 1)
        XCTAssertFalse(panel.isKeyWindow)
    }

    private func row(at point: NSPoint, in list: NSScrollView) -> NotchPreviewAnchor.RowTrackingView? {
        descendants(list).compactMap { $0 as? NotchPreviewAnchor.RowTrackingView }.first {
            $0.bounds.intersection($0.visibleRect).contains($0.convert(point, from: nil))
        }
    }
}

private final class ScrollSample: NSEvent, @unchecked Sendable {
    weak var destination: NSWindow?
    var point = CGPoint.zero
    var vertical: CGFloat = 0
    var horizontal: CGFloat = 0
    var precise = false
    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { destination }
    let sampleTime = ProcessInfo.processInfo.systemUptime
    override var timestamp: TimeInterval { sampleTime }
    override var locationInWindow: NSPoint { point }
    override var hasPreciseScrollingDeltas: Bool { precise }
    override var isDirectionInvertedFromDevice: Bool { false }
    override var scrollingDeltaX: CGFloat { horizontal }
    override var scrollingDeltaY: CGFloat { vertical }
    override var deltaY: CGFloat { precise ? vertical / 10 : vertical }
    override var deltaX: CGFloat { precise ? horizontal / 10 : horizontal }
    var samplePhase: NSEvent.Phase = []
    override var phase: NSEvent.Phase { samplePhase }
    override var momentumPhase: NSEvent.Phase { [] }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
}
