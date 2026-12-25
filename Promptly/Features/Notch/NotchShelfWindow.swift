import AppKit
import SwiftUI

/// The window is exactly the current shelf bounds, never a half-screen input surface.
final class NotchShelfWindow: NSPanel {
    var allowsKeyboard = false
    var onDismiss: (() -> Void)?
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
        headerHeight = max(safeTop, 6)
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
        // One point of invisible hit area below the camera lets the pointer
        // reach the native button without adding a visible chin.
        frame.origin.y -= 1
        frame.size.height += 1
        return frame
    }

    var expandedFrame: CGRect { topFrame(width: 440, height: headerHeight + 280) }

    private func topFrame(width: CGFloat, height: CGFloat) -> CGRect {
        let center = cameraFrame?.midX ?? screenFrame.midX
        let x = min(max(screenFrame.minX, center - width / 2), screenFrame.maxX - width)
        return CGRect(x: x, y: screenFrame.maxY - height, width: width, height: height)
    }
}
