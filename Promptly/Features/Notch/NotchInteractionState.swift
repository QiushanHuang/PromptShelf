import Foundation

/// Pointer intent is separate from window visibility and keyboard ownership.
struct NotchInteractionState {
    enum Phase { case closed, preview, engaged }
    private(set) var phase = Phase.closed
    private(set) var pointerInside = false
    private(set) var suppressHoverUntilExit = false
    var isExpanded: Bool { phase != .closed }
    var isEngaged: Bool { phase == .engaged }

    func needsDelay(mode: NotchActivationMode) -> Bool {
        if pointerInside { return mode == .hover && phase == .closed && !suppressHoverUntilExit }
        return phase == .preview
    }

    mutating func entered() { pointerInside = true }
    mutating func exited() { pointerInside = false; suppressHoverUntilExit = false }
    mutating func hoverElapsed(mode: NotchActivationMode) {
        guard mode == .hover, pointerInside, !suppressHoverUntilExit, phase == .closed else { return }
        phase = .preview
    }
    mutating func exitDelayElapsed() {
        if !pointerInside, phase == .preview { phase = .closed }
    }
    mutating func engage() { phase = .engaged }
    mutating func dismiss() {
        phase = .closed
        suppressHoverUntilExit = pointerInside
    }
    mutating func modeChanged(_ mode: NotchActivationMode) {
        if mode == .click, phase == .preview { dismiss() }
    }
}
