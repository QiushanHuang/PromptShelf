import AppKit
import SwiftUI

/// The window is exactly the current shelf bounds, never a half-screen input surface.
final class NotchShelfWindow: NSPanel {
    var allowsKeyboard = false
    fileprivate weak var resultsAnchor: NSView?
    private var gestureAxis: Axis?
    var isShelfExpanded = false {
        didSet {
            acceptsMouseMovedEvents = isShelfExpanded
            if !isShelfExpanded { gestureAxis = nil }
        }
    }
    var onDismiss: (() -> Void)?
    weak var rowPreview: NotchPreviewPresenter?
    var onQuickCopy: ((Int) -> Void)?
    var onKey: ((UInt16, Bool) -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 80, height: 10),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        backgroundColor = .clear
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        hasShadow = false
        acceptsMouseMovedEvents = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        title = "PromptShelf"
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { allowsKeyboard }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onDismiss?()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved { rowPreview?.pointerMoved(to: event.locationInWindow) }
        // The pointer is normally still over the camera when a hover opens
        // the shelf. Forward the original gesture, preserving inertia and
        // device preferences, without making the nonactivating panel key.
        guard event.type == .scrollWheel, isShelfExpanded,
              event.modifierFlags.isDisjoint(with: [.command, .control, .shift]),
              let scroll = resultsAnchor?.enclosingScrollView, scroll.window === self,
              routesToResults(event) else {
            super.sendEvent(event)
            return
        }
        // Leave events over the list on the normal AppKit path. Only
        // redirect vertical gestures starting on the cap or other controls.
        if scroll.bounds.contains(scroll.convert(event.locationInWindow, from: nil)) {
            super.sendEvent(event)
        } else {
            scroll.scrollWheel(with: event)
        }
        if event.scrollingDeltaY != 0 {
            rowPreview?.resultsMoved(in: scroll, at: event.locationInWindow)
        }
    }

    private func routesToResults(_ event: NSEvent) -> Bool {
        let dx = abs(event.scrollingDeltaX)
        let dy = abs(event.scrollingDeltaY)
        let phase = event.phase
        let momentum = event.momentumPhase
        if phase.isEmpty && momentum.isEmpty { return dy > 0 && dy >= dx }
        if phase.contains(.began) || phase.contains(.mayBegin) { gestureAxis = nil }
        // Stay on the first axis through diagonal movement and momentum.
        // A zero-delta opening or closing sample still belongs to the gesture.
        if gestureAxis == nil && (dx > 0 || dy > 0) { gestureAxis = dy >= dx ? .vertical : .horizontal }
        let vertical = gestureAxis != .horizontal
        if phase.contains(.cancelled) || momentum.contains(.ended) || momentum.contains(.cancelled) {
            gestureAxis = nil
        }
        return vertical
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, let onQuickCopy,
           let key = event.charactersIgnoringModifiers, let number = Int(key), (1...5).contains(number) {
            if !event.isARepeat { onQuickCopy(number - 1) }
            return true
        }
        if !event.modifierFlags.isDisjoint(with: [.command, .control, .option]) {
            return super.performKeyEquivalent(with: event)
        }
        if [UInt16(53), 125, 126, 36].contains(event.keyCode) {
            onKey?(event.keyCode, event.modifierFlags.contains(.shift))
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class NotchTrackingView: NSView {
    var onHover: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

final class NotchShelfHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Identify the vertical document explicitly. The horizontal topic strip
/// has its own scroll view, even when both happen to be visible together.
struct NotchResultsAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> Marker { Marker(frame: .zero) }
    func updateNSView(_ view: Marker, context: Context) { }

    final class Marker: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? NotchShelfWindow)?.resultsAnchor = self
        }
    }
}

struct NotchShelfGeometry: Equatable {
    let screenFrame: CGRect
    let headerHeight: CGFloat
    let cameraFrame: CGRect?

    init(screen: NSScreen) {
        self.init(
            screenFrame: screen.frame,
            safeTop: screen.safeAreaInsets.top,
            left: screen.auxiliaryTopLeftArea,
            right: screen.auxiliaryTopRightArea
        )
    }

    init(screenFrame: CGRect, safeTop: CGFloat, left: CGRect? = nil, right: CGRect? = nil) {
        self.screenFrame = screenFrame
        // AppKit aligns a panel's height to whole points. A scaled display
        // can report a half-point inset, so size both endpoints consistently.
        headerHeight = max(safeTop.rounded(.up), 6)
        // The two auxiliary rectangles are in global screen coordinates.
        // Keep their fractional edges, even on a shifted or scaled display.
        guard safeTop > 0, let left, let right, right.minX > left.maxX,
              left.maxX >= screenFrame.minX, right.minX <= screenFrame.maxX else {
            cameraFrame = nil
            return
        }
        cameraFrame = CGRect(
            x: left.maxX,
            y: screenFrame.maxY - safeTop,
            width: right.minX - left.maxX,
            height: safeTop
        )
    }

    var closedFrame: CGRect {
        guard var frame = cameraFrame else {
            return topFrame(width: 80, height: headerHeight + 4)
        }
        // Keep one hit point below the aligned cap, with no painted chin.
        frame.size.height = headerHeight + 1
        frame.origin.y = screenFrame.maxY - frame.height
        return frame
    }

    var expandedFrame: CGRect { topFrame(width: 440, height: headerHeight + 280) }

    private func topFrame(width: CGFloat, height: CGFloat) -> CGRect {
        let center = cameraFrame?.midX ?? screenFrame.midX
        let x = min(max(screenFrame.minX, center - width / 2), screenFrame.maxX - width)
        return CGRect(x: x, y: screenFrame.maxY - height, width: width, height: height)
    }
}
