import AppKit
import KeyboardShortcuts

@MainActor
protocol HotkeyManaging: AnyObject {
    var onOpenLauncher: (() -> Void)? { get set }
    func start()
    func stop()
}

protocol HotkeyShortcutProviding {
    func getShortcut() -> KeyboardShortcuts.Shortcut?
    func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut)
    func onKeyUp(_ action: @escaping () -> Void)
}

struct KeyboardShortcutsProvider: HotkeyShortcutProviding {
    func getShortcut() -> KeyboardShortcuts.Shortcut? {
        KeyboardShortcuts.getShortcut(for: .openLauncher)
    }

    func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut) {
        KeyboardShortcuts.setShortcut(shortcut, for: .openLauncher)
    }

    func onKeyUp(_ action: @escaping () -> Void) {
        KeyboardShortcuts.onKeyUp(for: .openLauncher, action: action)
    }
}

#if UI_TEST_HOST
final class UITestKeyboardShortcutsProvider: HotkeyShortcutProviding {
    private var shortcut = KeyboardShortcuts.Shortcut(.p, modifiers: [.command, .shift])
    private var action: (() -> Void)?

    func getShortcut() -> KeyboardShortcuts.Shortcut? { shortcut }
    func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut) { self.shortcut = shortcut }
    func onKeyUp(_ action: @escaping () -> Void) { self.action = action }
}
#endif

@MainActor
struct ShortcutDisplayProvider {
    private let shortcutProvider: () -> KeyboardShortcuts.Shortcut?

    init(shortcutProvider: @escaping () -> KeyboardShortcuts.Shortcut? = {
        KeyboardShortcuts.getShortcut(for: .openLauncher)
    }) {
        self.shortcutProvider = shortcutProvider
    }

    var currentLabel: String {
        shortcutProvider()?.description ?? L10n.text("未设置", "Not Set")
    }
}

@MainActor
final class HotkeyManager: HotkeyManaging {
    private let keyboardShortcuts: any HotkeyShortcutProviding
    private let userDefaults: UserDefaults

    var onOpenLauncher: (() -> Void)?

    init(
        keyboardShortcuts: any HotkeyShortcutProviding = KeyboardShortcutsProvider(),
        userDefaults: UserDefaults = .standard
    ) {
        self.keyboardShortcuts = keyboardShortcuts
        self.userDefaults = userDefaults
    }

    func start() {
        // Seed default only once. Otherwise users can never keep the shortcut disabled.
        if !userDefaults.bool(forKey: LauncherShortcutSettings.didSeedDefaultKey) {
            if keyboardShortcuts.getShortcut() == nil {
                keyboardShortcuts.setShortcut(LauncherShortcutSettings.defaultShortcut)
            }
            userDefaults.set(true, forKey: LauncherShortcutSettings.didSeedDefaultKey)
        }

        // THEN register the listener
        keyboardShortcuts.onKeyUp { [weak self] in
            self?.onOpenLauncher?()
        }
    }

    func stop() {
        // Keep user's configured shortcut; only clear in-memory handlers.
        onOpenLauncher = nil
    }
}
