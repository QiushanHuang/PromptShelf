import AppKit
import SwiftUI

/// Native button semantics make mouse and Accessibility activation use the same action.
final class NotchEntryControl: NSButton {
    var onActivate: (() -> Void)?
    private let entrySize: NSSize
    private let usesNotchStyle: Bool
    private var hoverTrackingArea: NSTrackingArea?
    private var mouseMonitor: Any?
    private var hovered = false

    init(size: NSSize, usesNotchStyle: Bool, onActivate: @escaping () -> Void) {
        self.onActivate = onActivate
        entrySize = size
        self.usesNotchStyle = usesNotchStyle
        super.init(frame: NSRect(origin: .zero, size: size))
        title = ""
        font = .systemFont(ofSize: 12, weight: .semibold)
        image = nil
        imagePosition = .imageLeading
        imageScaling = .scaleProportionallyDown
        contentTintColor = usesNotchStyle ? .white : .labelColor
        isBordered = false
        isContinuous = false
        refusesFirstResponder = true
        focusRingType = .none
        target = self
        action = #selector(activateEntry)
        refreshLanguage()
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshLanguage(_:)), name: .promptShelfLanguageDidChange, object: nil
        )
        setAccessibilityIdentifier("notch.openLauncher")
        wantsLayer = true
        layer?.cornerRadius = 0
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @objc private func refreshLanguage(_ notification: Notification? = nil) {
        let label = L10n.text("打开 PromptShelf", "Open PromptShelf")
        toolTip = label
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
        guard NotchDiagnostic.isEnabled, let window else { return }
        NotchDiagnostic.record("entry.controlAttached", details: diagnosticDetails())
        mouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self, weak window] event in
            guard let self, NotchDiagnostic.isEntryWindow(event.window, entryWindow: window) else { return event }
            self.recordMouse("entry.localMouseDown", event: event)
            return event
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverTrackingArea == nil else { return }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil
        )
        hoverTrackingArea = area
        addTrackingArea(area)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        hovered = true
        needsDisplay = true
        recordMouse("entry.mouseEntered", event: event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hovered = false
        needsDisplay = true
        recordMouse("entry.mouseExited", event: event)
    }

    override func mouseDown(with event: NSEvent) {
        recordMouse("entry.mouseDown", event: event)
        super.mouseDown(with: event)
    }

    private func diagnosticDetails() -> [String: String] {
        var details = NotchDiagnostic.entryDetails(window: window, control: self)
        details["enabled"] = String(isEnabled)
        details["acceptsFirstMouse"] = String(acceptsFirstMouse(for: nil))
        details["needsPanelToBecomeKey"] = String(needsPanelToBecomeKey)
        return details
    }

    private func recordMouse(_ name: String, event: NSEvent) {
        guard NotchDiagnostic.isEnabled else { return }
        var details = diagnosticDetails()
        details["locationInWindow"] = NSStringFromPoint(event.locationInWindow)
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            details["eventNumber"] = String(event.eventNumber)
        }
        details["eventType"] = String(event.type.rawValue)
        NotchDiagnostic.record(name, details: details)
    }

    override func draw(_ dirtyRect: NSRect) {
        // A built-in camera supplies its own silhouette. Only hint at the
        // lower hit edge while the pointer is actually over the notch.
        if usesNotchStyle {
            guard hovered else { return }
            NSColor.white.withAlphaComponent(0.32).setFill()
            let y = isFlipped ? bounds.maxY - 1 : bounds.minY
            let edge = NSRect(x: bounds.midX - 9, y: y, width: 18, height: 1)
            NSBezierPath(roundedRect: edge, xRadius: 0.5, yRadius: 0.5).fill()
            return
        }
        NSColor.white.withAlphaComponent(hovered ? 0.46 : 0.16).setFill()
        NSBezierPath(
            roundedRect: NSRect(x: bounds.midX - 12, y: isFlipped ? bounds.height - 3 : 1, width: 24, height: 2),
            xRadius: 1,
            yRadius: 1
        ).fill()
    }

    override var intrinsicContentSize: NSSize { entrySize }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    @objc private func activateEntry() {
        if NotchDiagnostic.isEnabled { NotchDiagnostic.record("entry.action", details: diagnosticDetails()) }
        guard isEnabled else { return }
        onActivate?()
    }
}

struct NotchEntryButton: NSViewRepresentable {
    let size: NSSize
    let usesNotchStyle: Bool
    let activate: () -> Void

    func makeNSView(context: Context) -> NotchEntryControl {
        NotchEntryControl(size: size, usesNotchStyle: usesNotchStyle, onActivate: activate)
    }

    func updateNSView(_ view: NotchEntryControl, context: Context) {
        view.onActivate = activate
    }
}
