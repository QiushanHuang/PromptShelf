import AppKit
import SwiftUI

/// AppKit's activeAlways tracking also works in a hover-open (non-key) shelf.
/// This view is behind the controls and never intercepts their clicks.
struct NotchPreviewAnchor: NSViewRepresentable {
    let prompt: Prompt
    let preview: NotchPreviewPresenter
    let enabled: Bool

    func makeNSView(context: Context) -> RowTrackingView {
        RowTrackingView(frame: .zero)
    }

    func updateNSView(_ view: RowTrackingView, context: Context) {
        view.configure(prompt, preview: preview, enabled: enabled)
    }

    static func dismantleNSView(_ view: RowTrackingView, coordinator: ()) {
        view.exitRow()
    }

    final class RowTrackingView: NSView {
        private var tracking: NSTrackingArea?
        private weak var preview: NotchPreviewPresenter?
        private var prompt: Prompt?
        private var inside = false
        private var enabled = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            guard tracking == nil else { return }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            tracking = area
        }

        func configure(_ next: Prompt, preview: NotchPreviewPresenter, enabled: Bool) {
            let changed = prompt?.id != next.id || prompt?.name != next.name || prompt?.content != next.content
            let needsRefresh = changed || enabled != self.enabled || preview !== self.preview
            if inside && needsRefresh, let prompt { self.preview?.leave(prompt.id) }
            self.preview = preview
            self.prompt = next
            self.enabled = enabled
            if inside && needsRefresh { enterRow() }
        }

        override func mouseEntered(with event: NSEvent) { enterRow() }
        override func mouseExited(with event: NSEvent) { exitRow() }

        override func mouseMoved(with event: NSEvent) {
            // The list can appear underneath a stationary pointer after loading.
            if !inside { enterRow() }
        }

        func enterRow() {
            guard let prompt, let window, !visibleRect.isEmpty else { return }
            inside = true
            guard enabled else { return }
            let center = convert(NSPoint(x: visibleRect.midX, y: visibleRect.midY), to: nil)
            preview?.enter(prompt, rowMidY: window.convertPoint(toScreen: center).y)
        }

        func exitRow() {
            inside = false
            if let prompt { preview?.leave(prompt.id) }
        }
    }
}
