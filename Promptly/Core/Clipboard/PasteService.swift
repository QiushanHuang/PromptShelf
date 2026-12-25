import AppKit
import Carbon.HIToolbox
import OSLog

@MainActor
protocol PasteServicing {
    func copyAndPaste(
        _ text: String,
        beforePaste: @escaping () -> Void,
        completion: @escaping (PasteOutcome) -> Void
    )
}

enum PasteOutcome: Equatable {
    /// The paste event was attempted after trust was confirmed at the dismissal boundary.
    case pasteScheduled
    case copiedOnly
}

@MainActor
final class PasteService: PasteServicing {
    static let shared = PasteService()

    typealias PasteScheduler = (@escaping @MainActor @Sendable () -> Void) -> Void

    private let clipboard: any ClipboardProviding
    private let accessibilityPermissionChecker: () -> Bool
    private let accessibilityPermissionRequester: () -> Void
    private let schedulePaste: PasteScheduler
    private let simulatePasteHandler: @MainActor @Sendable () -> Void
    private let logger = Logger(subsystem: "Promptly", category: "PasteService")
    private var hasRequestedAccessibilityThisSession = false

    init(
        clipboard: (any ClipboardProviding)? = nil,
        accessibilityPermissionChecker: @escaping () -> Bool = { AXIsProcessTrusted() },
        accessibilityPermissionRequester: (() -> Void)? = nil,
        schedulePaste: PasteScheduler? = nil,
        simulatePasteHandler: (@MainActor @Sendable () -> Void)? = nil
    ) {
        self.clipboard = clipboard ?? ClipboardManager.shared
        self.accessibilityPermissionChecker = accessibilityPermissionChecker
        self.accessibilityPermissionRequester = accessibilityPermissionRequester ?? {
            _ = AccessibilityService.shared.requestPermissionIfNeeded(showPrompt: true)
        }
        self.schedulePaste = schedulePaste ?? { action in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: action)
        }
        self.simulatePasteHandler = simulatePasteHandler ?? {
            PasteService.defaultSimulatePaste()
        }
    }

    func copyAndPaste(
        _ text: String,
        beforePaste: @escaping () -> Void,
        completion: @escaping (PasteOutcome) -> Void
    ) {
        clipboard.copy(text)

        guard accessibilityPermissionChecker() else {
            logger.warning("Accessibility permission not granted — copy-only fallback")
            promptForAccessibility()
            completion(.copiedOnly)
            return
        }

        schedulePaste { [weak self, simulatePasteHandler] in
            guard let self else { return }
            guard self.accessibilityPermissionChecker() else {
                self.logger.warning("Accessibility permission revoked before paste — keeping copied-only fallback")
                self.promptForAccessibility()
                completion(.copiedOnly)
                return
            }
            beforePaste()

            // Phase two deliberately runs in a later scheduler turn so the previously active app can regain focus.
            // Trust confirmed above is the final authorization point; a later revoke does not silently change outcome.
            self.schedulePaste {
                simulatePasteHandler()
                completion(.pasteScheduled)
            }
        }
    }

    // MARK: - Private

    nonisolated private static func defaultSimulatePaste() {
        let source = CGEventSource(stateID: .hidSystemState)
        let vKey = CGKeyCode(kVK_ANSI_V)

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        keyDown?.flags = .maskCommand

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func promptForAccessibility() {
        guard !hasRequestedAccessibilityThisSession else {
            logger.info("Skipping repeated accessibility permission request in same session")
            return
        }
        hasRequestedAccessibilityThisSession = true
        accessibilityPermissionRequester()
    }
}
