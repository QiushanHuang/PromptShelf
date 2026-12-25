import AppKit
import GRDB
import SwiftUI
import XCTest
@testable import Promptly

@MainActor
final class NotchPreviewPresenterTests: XCTestCase {
    private var shelf: NotchShelfWindow?
    private var preview: NotchPreviewPresenter?
    private var presenter: NotchShelfPresenter?
    private var model: LauncherViewModel?
    private var suite: String?
    private let short = Prompt(
        name: "核对研究目标",
        content: "请用自己的话复述我想解决的问题，以及我希望得到什么结果。\n\n把已确认的要求和你的推断分开，只追问会改变方案的关键问题。"
    )
    private let long = Prompt(name: "检查实验设计", content: String(repeating: "先检查研究目标，再核对实验设计。\n", count: 70))

    override func tearDown() async throws {
        preview?.invalidate()
        presenter?.hide()
        if presenter == nil { shelf?.close() }
        model?.cleanup()
        if let suite { UserDefaults.standard.removePersistentDomain(forName: suite) }
        shelf = nil
        preview = nil
        presenter = nil
        model = nil
    }

    func test_fastPassDoesNotOpenPanelAndLateExitCannotCancelTheNextRow() async throws {
        let (shelf, preview) = try makePreview()
        let middle = shelf.frame.midY
        preview.enter(short, rowMidY: middle)
        preview.leave(short.id)
        await pause(130)
        XCTAssertNil(preview.panel)
        preview.enter(short, rowMidY: middle)
        preview.enter(long, rowMidY: middle - 32)
        preview.leave(short.id)
        XCTAssertNil(preview.displayedID)
        await waitUntil { preview.displayedID == self.long.id }
        let card = try XCTUnwrap(preview.panel)
        XCTAssertTrue(card.parent === shelf)
        XCTAssertTrue(card.isVisible)
        XCTAssertFalse(card.canBecomeKey)
        XCTAssertFalse(card.canBecomeMain)
        XCTAssertFalse(card.frame.intersects(shelf.frame))
        XCTAssertEqual(card.frame.height, 400, accuracy: 1)
        preview.enter(short, rowMidY: middle)
        await waitUntil { preview.displayedID == self.short.id }
        XCTAssertTrue(card === preview.panel)
        XCTAssertLessThan(card.frame.height, 220)
        await pause(140)
        let content = try XCTUnwrap(card.contentView)
        let scroll = try XCTUnwrap(find(NSScrollView.self, in: content))
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertLessThanOrEqual(document.frame.height, scroll.documentVisibleRect.height + 1)
        try attach(content, name: "short-preview")
        preview.leave(short.id)
        await waitUntil { !card.isVisible }
        XCTAssertNil(card.parent)
    }

    func test_invalidatingPendingOrVisibleContentCannotBringItBack() async throws {
        let (shelf, preview) = try makePreview()
        preview.enter(short, rowMidY: shelf.frame.midY)
        await waitUntil { preview.panel?.isVisible == true }
        let card = try XCTUnwrap(preview.panel)
        preview.enter(long, rowMidY: shelf.frame.midY)
        preview.invalidate()
        await pause(140)
        XCTAssertNil(preview.panel)
        XCTAssertFalse(card.isVisible)
        XCTAssertNil(card.parent)
        XCTAssertNil(preview.displayedID)
        preview.enter(short, rowMidY: shelf.frame.midY)
        await pause(140)
        XCTAssertNil(preview.panel)
    }

    func test_hoverShelfStaysOpenAcrossGapAndAllowsScrollingToLastLine() async throws {
        let (panel, tracking) = try makePresenter()
        let closed = panel.frame
        let hover = try XCTUnwrap(tracking.onHover)
        tracking.onHover = nil
        hover(true)
        await waitUntil { self.anchor(tracking) != nil && self.model?.isSearching == false }
        let row = try XCTUnwrap(anchor(tracking))
        XCTAssertNil(row.hitTest(.zero))
        XCTAssertTrue(row.trackingAreas.contains { $0.options.contains(.activeAlways) })
        row.enterRow()
        await waitUntil { self.child(panel)?.isVisible == true }
        let card = try XCTUnwrap(child(panel))
        let cardTracking = try XCTUnwrap(card.contentView as? NotchTrackingView)
        let cardHover = try XCTUnwrap(cardTracking.onHover)
        cardTracking.onHover = nil
        row.exitRow()
        hover(false)
        await pause(50)
        cardHover(true)
        await pause(410)
        XCTAssertTrue(card.isVisible)
        try attach(cardTracking, name: "long-preview")
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertNotEqual(panel.frame, closed)
        guard let scroll = find(NSScrollView.self, in: cardTracking), let document = scroll.documentView else {
            XCTFail("The full preview should have a native scrolling region")
            return
        }
        XCTAssertGreaterThan(document.frame.height, scroll.documentVisibleRect.height)
        let end = document.bounds.maxY - scroll.documentVisibleRect.height
        scroll.contentView.scroll(to: NSPoint(x: 0, y: end))
        scroll.reflectScrolledClipView(scroll.contentView)
        await pause(120)
        XCTAssertEqual(scroll.documentVisibleRect.minY, end, accuracy: 1)
        cardHover(false)
        await waitUntil { !card.isVisible && panel.frame == closed }
    }

    func test_clickThroughRowDoesNotLoseFocusAndQueryDismissesPreview() async throws {
        let (panel, tracking) = try makePresenter()
        tracking.onHover = nil
        await waitUntil { self.find(NotchEntryControl.self, in: tracking) != nil }
        try XCTUnwrap(find(NotchEntryControl.self, in: tracking)).performClick(nil)
        XCTAssertTrue(panel.isKeyWindow)
        // Isolate the asynchronous wait for database rows from ambient app
        // switches. Reinstall dismissal before opening the child panel.
        let dismiss = try XCTUnwrap(panel.onDismiss)
        panel.onDismiss = nil
        await waitUntil {
            tracking.layoutSubtreeIfNeeded()
            guard let row = self.anchor(tracking) else { return false }
            return row.window === panel && !row.visibleRect.isEmpty && self.model?.isSearching == false
                && panel.firstResponder is NSTextView && panel.occlusionState.contains(.visible)
        }
        let model = try XCTUnwrap(model)
        let initial = model.selectedResultId
        let row = try XCTUnwrap(anchor(tracking))
        panel.makeKey()
        panel.onDismiss = dismiss
        let event = try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseEntered,
            location: row.convert(CGPoint(x: 4, y: 4), to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            trackingNumber: 0,
            userData: nil
        ))
        row.mouseEntered(with: event)
        await waitUntil { self.child(panel)?.isVisible == true }
        let card = try XCTUnwrap(child(panel))
        XCTAssertTrue(panel.firstResponder is NSTextView)
        XCTAssertTrue(panel.isKeyWindow)
        XCTAssertEqual(model.selectedResultId, initial)
        model.searchNotch("无匹配结果")
        await waitUntil { !card.isVisible && !model.isSearching }
        XCTAssertTrue(model.visibleResults.isEmpty)
        XCTAssertNil(card.parent)
    }

    func test_refreshingHoveredContentAndLeavingBeforeTheTimerDoesNotResurrectOldText() async throws {
        let (panel, preview) = try makePreview()
        let row = NotchPreviewAnchor.RowTrackingView(frame: CGRect(x: 20, y: 26, width: 300, height: 30))
        try XCTUnwrap(panel.contentView).addSubview(row)
        row.configure(short, preview: preview, enabled: true)
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved,
            location: CGPoint(x: 40, y: 35),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 0,
            pressure: 0
        ))
        row.mouseMoved(with: event)
        await waitUntil { preview.displayedID == self.short.id }
        let card = try XCTUnwrap(preview.panel)
        var edited = short
        edited.content = long.content
        row.configure(edited, preview: preview, enabled: true)
        await waitUntil { card.frame.height == 400 }
        row.configure(edited, preview: preview, enabled: false)
        await waitUntil { !card.isVisible }
        row.configure(short, preview: preview, enabled: true)
        preview.leaveShelf()
        await pause(120)
        XCTAssertFalse(card.isVisible)
        XCTAssertNil(preview.displayedID)
    }

    func test_noCameraFallbackStillHasCurvedShoulders() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let small = NotchShelfGeometry(screenFrame: screen, safeTop: 0)
        let outline = small.restingShape.path(in: CGRect(origin: .zero, size: small.closedFrame.size))
        XCTAssertFalse(outline.contains(CGPoint(x: 3, y: 9)))
        XCTAssertTrue(outline.contains(CGPoint(x: 40, y: 9)))
    }

    private func attach(_ view: NSView, name: String) throws {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let snapshot = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        snapshot.name = name
        snapshot.lifetime = .keepAlways
        add(snapshot)
    }

    private func makePreview() throws -> (NotchShelfWindow, NotchPreviewPresenter) {
        let panel = NotchShelfWindow()
        let screen = try XCTUnwrap(NSScreen.main)
        let frame = NotchShelfGeometry(screen: screen).expandedFrame
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        let controller = NotchPreviewPresenter(shelf: panel)
        shelf = panel
        preview = controller
        return (panel, controller)
    }

    private func makePresenter() throws -> (NotchShelfWindow, NotchTrackingView) {
        let database = try TestDatabaseHelper.makeTestDatabase()
        let name = "NotchPreviewTests." + UUID().uuidString
        suite = name
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let settings = AppSettings(userDefaults: defaults)
        settings.notchActivationMode = .hover
        let item = long
        let model = LauncherViewModel(
            searchEngine: SearchEngine(dbWriter: database),
            promptRepo: PromptRepository(dbWriter: database),
            settings: settings,
            searchAction: { query in query.isEmpty ? [SearchResult(prompt: item, rank: 0, folderPath: nil)] : [] }
        )
        self.model = model
        let presenter = NotchShelfPresenter(viewModel: model, settings: settings)
        self.presenter = presenter
        let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
        presenter.show(onActivate: {})
        let window = try XCTUnwrap(NSApp.windows.compactMap { $0 as? NotchShelfWindow }
            .first { !existing.contains(ObjectIdentifier($0)) })
        shelf = window
        return (window, try XCTUnwrap(window.contentView as? NotchTrackingView))
    }

    private func anchor(_ view: NSView) -> NotchPreviewAnchor.RowTrackingView? {
        find(NotchPreviewAnchor.RowTrackingView.self, in: view)
    }

    private func child(_ window: NSWindow) -> NotchPreviewPanel? {
        window.childWindows?.compactMap { $0 as? NotchPreviewPanel }.first
    }

    private func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let found = view as? T { return found }
        for subview in view.subviews {
            if let found = find(type, in: subview) { return found }
        }
        return nil
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline { await pause(20) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    private func pause(_ milliseconds: UInt64) async {
        try? await Task.sleep(nanoseconds: milliseconds * 1_000_000)
    }
}
