import AppKit
import SwiftUI

/// AppKit's activeAlways tracking also works in a hover-open (non-key) shelf.
/// This view is behind the controls and never intercepts their clicks.
struct NotchPreviewAnchor: NSViewRepresentable {
    let prompt: Prompt
    let preview: NotchPreviewPresenter
    let enabled: Bool

    func makeNSView(context: Context) -> RowTrackingView {
        let view = RowTrackingView(frame: .zero)
        // AppKit may report the entire scroll viewport as the visibleRect
        // of an unclipped child. Each tracking area belongs to one row.
        view.clipsToBounds = true
        return view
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

        func enterRow(afterScroll: Bool = false) {
            let part = bounds.intersection(visibleRect)
            guard let prompt, let window, !part.isEmpty else { return }
            inside = true
            guard enabled else { return }
            let center = convert(NSPoint(x: part.midX, y: part.midY), to: nil)
            preview?.enter(prompt, rowMidY: window.convertPoint(toScreen: center).y, afterScroll: afterScroll)
        }

        // Tracking areas do not always deliver an enter on a stationary
        // pointer. Resolve the visible row once, after the document settles.
        static func row(at point: NSPoint, in view: NSView) -> RowTrackingView? {
            guard !view.isHidden, view.visibleRect.contains(view.convert(point, from: nil)) else { return nil }
            if let row = view as? RowTrackingView {
                return row.bounds.contains(row.convert(point, from: nil)) ? row : nil
            }
            for subview in view.subviews {
                if let found = row(at: point, in: subview) { return found }
            }
            return nil
        }

        func exitRow() {
            inside = false
            if let prompt { preview?.leave(prompt.id) }
        }
    }
}
