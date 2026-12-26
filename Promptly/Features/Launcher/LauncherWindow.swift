import AppKit
import SwiftUI

final class LauncherWindow: NSPanel {
    // MARK: - Key Codes

    private enum KeyCode {
        static let escape: UInt16 = 53
        static let `return`: UInt16 = 36
        static let arrowUp: UInt16 = 126
        static let arrowDown: UInt16 = 125
        // Note: arrowLeft (123) and arrowRight (124) NOT intercepted - allow TextField cursor movement
    }

    static var shortcutHelp: String {
        L10n.text(
            "↵ 复制\n⇧↵ 自动粘贴\n⌘E 编辑\n↑↓ 选择\nEsc 收起",
            "↵ Copy\n⇧↵ Auto-paste\n⌘E Edit\n↑↓ Select\nEsc Dismiss"
        )
    }

    // MARK: - Callbacks

    var onEscape: (() -> Void)?
    var onArrowUp: (() -> Void)?
    var onArrowDown: (() -> Void)?
    var onCommandE: (() -> Void)?
    var onShiftReturn: (() -> Void)?
    var onResignKey: (() -> Void)?

    var isOccluded: Bool { !occlusionState.contains(.visible) }

    // MARK: - Initialization

    init(rootView: AnyView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 500),
            styleMask: [.nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        // Keep dismissal in the coordinator so ordered-but-hidden windows cannot
        // masquerade as an open launcher after activation or Space changes.
        hidesOnDeactivate = false

        titleVisibility = .hidden
        titlebarAppearsTransparent = true

        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        contentView = NSHostingView(rootView: rootView)
    }

    override var canBecomeKey: Bool { true }

    func prepareForPresentation() {
        // This only runs for an explicit open request; never reactivate on a timer.
        if NSApp.isHidden { NSApp.unhide(nil) }
        if isMiniaturized { deminiaturize(nil) }
        alphaValue = 1
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    // MARK: - Key Handling

    // Note: performKeyEquivalent fires BEFORE keyDown.
    // Only intercept keys we explicitly handle; return false to let TextField process others.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = firstResponder as? NSTextView, editor.hasMarkedText() {
            return false
        }

        // Don't intercept if Command is held (except ⌘E) - allow ⌘A, ⌘C, ⌘V, etc.
        let hasCommand = event.modifierFlags.contains(.command)

        // Handle ⌘E specifically
        if hasCommand && event.charactersIgnoringModifiers == "e" {
            onCommandE?()
            return true
        }

        // Let other ⌘ shortcuts fall through to TextField
        if hasCommand { return super.performKeyEquivalent(with: event) }

        switch event.keyCode {
        case KeyCode.escape:
            onEscape?()
            return true
        case KeyCode.arrowUp:
            onArrowUp?()
            return true
        case KeyCode.arrowDown:
            onArrowDown?()
            return true
        case KeyCode.return where event.modifierFlags.contains(.shift):
            onShiftReturn?()
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }
}
