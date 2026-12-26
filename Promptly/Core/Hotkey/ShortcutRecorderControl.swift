import AppKit
import KeyboardShortcuts
import SwiftUI

/// Keeps recording and validation in KeyboardShortcuts; the adjacent Modify button only requests focus.
struct ShortcutRecorderControl: NSViewRepresentable {
    let name: KeyboardShortcuts.Name
    let focusRequest: Int
    let onChange: (KeyboardShortcuts.Shortcut?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(lastRequest: focusRequest) }

    func makeNSView(context: Context) -> KeyboardShortcuts.RecorderCocoa {
        Self.makeRecorder(name: name, onChange: onChange)
    }

    func updateNSView(_ recorder: KeyboardShortcuts.RecorderCocoa, context: Context) {
        recorder.shortcutName = name
        Self.updateLabels(recorder)
        context.coordinator.requestFocus(recorder, request: focusRequest)
    }

    static func dismantleNSView(_ recorder: KeyboardShortcuts.RecorderCocoa, coordinator: Coordinator) {
        // The library ends its event monitor and resumes normal shortcuts when editing ends.
        if recorder.currentEditor() != nil { recorder.window?.makeFirstResponder(nil) }
    }

    static func makeRecorder(
        name: KeyboardShortcuts.Name,
        onChange: @escaping (KeyboardShortcuts.Shortcut?) -> Void
    ) -> KeyboardShortcuts.RecorderCocoa {
        let recorder = KeyboardShortcuts.RecorderCocoa(for: name, onChange: onChange)
        recorder.setAccessibilityIdentifier("settings.shortcutRecorder")
        updateLabels(recorder)
        return recorder
    }

    private static func updateLabels(_ recorder: KeyboardShortcuts.RecorderCocoa) {
        // The recorder manages its own placeholder and event monitor while it has focus.
        if recorder.currentEditor() == nil {
            recorder.placeholderString = L10n.text("录制快捷键", "Record Shortcut")
        }
        recorder.setAccessibilityLabel(L10n.text("唤出面板快捷键", "Open Quick Panel shortcut"))
        recorder.setAccessibilityHelp(L10n.text(
            "点击“修改快捷键”后按下新的组合键。按 Escape 取消录制。",
            "Click Change Shortcut, then press a new key combination. Press Escape to cancel."
        ))
    }

    @MainActor final class Coordinator {
        private var lastRequest: Int
        init(lastRequest: Int) { self.lastRequest = lastRequest }

        func requestFocus(_ recorder: KeyboardShortcuts.RecorderCocoa, request: Int) {
            guard lastRequest != request else { return }
            lastRequest = request
            DispatchQueue.main.async { [weak recorder, weak self] in
                guard let recorder, self?.lastRequest == request,
                      let window = recorder.window, window.isVisible else { return }
                NSApp.activate(ignoringOtherApps: true)
                window.makeKey()
                // The library briefly prevents initial focus when a window becomes key.
                // Focus after those notifications settle, instead of racing that reset.
                DispatchQueue.main.async { [weak recorder, weak self] in
                    guard let recorder, self?.lastRequest == request,
                          recorder.window === window, window.isVisible else { return }
                    _ = window.makeFirstResponder(recorder)
                }
            }
        }
    }
}
