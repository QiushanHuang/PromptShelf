import AppKit
import Combine
import KeyboardShortcuts

@MainActor
final class LauncherShortcutSettings: ObservableObject {
    static let defaultShortcut = KeyboardShortcuts.Shortcut(.p, modifiers: [.command, .shift])
    static let didSeedDefaultKey = "didSeedDefaultShortcut"

    static var editingName: KeyboardShortcuts.Name {
        #if UI_TEST_HOST
        return isolatedTestName
        #else
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return isolatedTestName }
        return .openLauncher
        #endif
    }

    private static var isolatedTestName: KeyboardShortcuts.Name {
        // A default value would make the library register that chord globally at initialization.
        .init("uiTesting.openLauncher.\(ProcessInfo.processInfo.processIdentifier)")
    }

    @Published private(set) var shortcut: KeyboardShortcuts.Shortcut?
    @Published private var defaultUnavailable = false

    var errorMessage: String? {
        guard defaultUnavailable else { return nil }
        return L10n.text(
            "默认快捷键当前不可用，请录制其他组合。",
            "The default shortcut is unavailable. Record a different key combination."
        )
    }

    private let read: () -> KeyboardShortcuts.Shortcut?
    private let write: (KeyboardShortcuts.Shortcut?) -> Void
    private let markConfigured: () -> Void
    private let defaultIsReserved: () -> Bool

    var isDefault: Bool { shortcut == Self.defaultShortcut }

    init(
        read: @escaping () -> KeyboardShortcuts.Shortcut?,
        write: @escaping (KeyboardShortcuts.Shortcut?) -> Void,
        markConfigured: @escaping () -> Void,
        defaultIsReserved: @escaping () -> Bool
    ) {
        self.read = read
        self.write = write
        self.markConfigured = markConfigured
        self.defaultIsReserved = defaultIsReserved
        shortcut = read()
    }

    convenience init(name: KeyboardShortcuts.Name, defaults: UserDefaults = .standard) {
        self.init(
            read: { KeyboardShortcuts.getShortcut(for: name) },
            write: { KeyboardShortcuts.setShortcut($0, for: name) },
            markConfigured: {
                guard name.rawValue == KeyboardShortcuts.Name.openLauncher.rawValue else { return }
                defaults.set(true, forKey: Self.didSeedDefaultKey)
            },
            defaultIsReserved: DefaultShortcutAvailability.isUnavailable
        )
    }

    /// The native recorder has already validated and persisted the user's chord.
    func recorderDidChange(_ value: KeyboardShortcuts.Shortcut?) {
        markConfigured()
        shortcut = value
        defaultUnavailable = false
    }

    func refresh() { shortcut = read() }

    func clear() {
        write(nil)
        markConfigured()
        refresh()
        defaultUnavailable = false
    }

    func restoreDefault() {
        guard !defaultIsReserved() else {
            defaultUnavailable = true
            return
        }
        write(Self.defaultShortcut)
        markConfigured()
        refresh()
        defaultUnavailable = false
    }
}
