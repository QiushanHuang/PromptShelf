import AppKit
import SwiftUI

/// Routes keys only inside this panel; IME composition keeps all of its own events.
struct PanelKeyboardRouter: NSViewRepresentable {
    let viewModel: LauncherViewModel
    var visibility: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> RoutingView {
        let view = RoutingView()
        view.viewModel = viewModel
        view.visibility = visibility
        return view
    }

    func updateNSView(_ nsView: RoutingView, context: Context) {
        nsView.viewModel = viewModel
        nsView.visibility = visibility
    }

    @MainActor final class RoutingView: NSView {
        weak var viewModel: LauncherViewModel?
        private var monitor: Any?
        var visibility: ((Bool) -> Void)?
        private var visibilityObserver: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            if let visibilityObserver {
                NotificationCenter.default.removeObserver(visibilityObserver)
                self.visibilityObserver = nil
            }
            guard let window else { return }
            visibilityObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let window = self.window else { return }
                    self.visibility?(window.isVisible && window.occlusionState.contains(.visible))
                }
            }
            if viewModel?.onDismiss == nil {
                viewModel?.onDismiss = { [weak window] in window?.orderOut(nil) }
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      let model = self.viewModel else { return event }
                if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if flags.contains(.command) {
                    if event.charactersIgnoringModifiers == "e" { model.editSelected(); return nil }
                    return event
                }
                guard !flags.contains(.control), !flags.contains(.option) else { return event }
                switch event.keyCode {
                case 53: model.dismiss()
                case 125 where !flags.contains(.shift): model.moveSelectionDown()
                case 126 where !flags.contains(.shift): model.moveSelectionUp()
                case 36 where flags.contains(.shift): model.copyAndPasteSelected()
                default: return event
                }
                return nil
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let visibilityObserver { NotificationCenter.default.removeObserver(visibilityObserver) }
        }
    }
}
