import XCTest
import KeyboardShortcuts
@testable import Promptly

@MainActor
final class HotkeyManagerTests: XCTestCase {
    #if UI_TEST_HOST
    func test_uiTestProvider_isDeterministicAndInMemory() {
        let sut = UITestKeyboardShortcutsProvider()

        XCTAssertEqual(sut.getShortcut()?.description, "⇧⌘P")
        sut.setShortcut(.init(.k, modifiers: [.option]))
        XCTAssertEqual(sut.getShortcut()?.description, "⌥K")
    }
    #endif

    func test_shortcutDisplay_usesConfiguredShortcutAndNotSetFallback() {
        var shortcut: KeyboardShortcuts.Shortcut? = .init(.p, modifiers: [.command, .shift])
        let sut = ShortcutDisplayProvider(shortcutProvider: { shortcut })

        XCTAssertEqual(sut.currentLabel, "⇧⌘P")

        shortcut = nil
        XCTAssertEqual(sut.currentLabel, L10n.isEnglish ? "Not Set" : "未设置")
    }
    private var defaults: UserDefaults?
    private var suiteName: String?

    override func setUp() async throws {
        let suite = "HotkeyManagerTests-\(UUID().uuidString)"
        suiteName = suite
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        self.defaults = defaults
    }

    override func tearDown() async throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
    }

    func test_start_seedsDefaultShortcutOnlyOnce() throws {
        let provider = HotkeyShortcutProviderMock()
        let sut = HotkeyManager(
            keyboardShortcuts: provider,
            userDefaults: try XCTUnwrap(defaults)
        )

        sut.start()
        sut.start()

        XCTAssertEqual(provider.setShortcutCallCount, 1)
    }

    func test_start_whenShortcutAlreadyExists_doesNotOverride() throws {
        let provider = HotkeyShortcutProviderMock(
            existingShortcut: KeyboardShortcuts.Shortcut(.k, modifiers: [.command])
        )
        let sut = HotkeyManager(
            keyboardShortcuts: provider,
            userDefaults: try XCTUnwrap(defaults)
        )

        sut.start()

        XCTAssertEqual(provider.setShortcutCallCount, 0)
    }

    func test_restartKeepsAnExplicitlyClearedShortcutDisabled() throws {
        let defaults = try XCTUnwrap(defaults)
        defaults.set(true, forKey: LauncherShortcutSettings.didSeedDefaultKey)
        let provider = HotkeyShortcutProviderMock()
        let sut = HotkeyManager(keyboardShortcuts: provider, userDefaults: defaults)
        sut.start()
        XCTAssertNil(provider.getShortcut())
        XCTAssertEqual(provider.setShortcutCallCount, 0)
    }

    func test_registeredKeyUpHandler_invokesOnOpenLauncher() throws {
        let provider = HotkeyShortcutProviderMock()
        let sut = HotkeyManager(
            keyboardShortcuts: provider,
            userDefaults: try XCTUnwrap(defaults)
        )

        var openLauncherCallCount = 0
        sut.onOpenLauncher = { openLauncherCallCount += 1 }
        sut.start()

        provider.triggerKeyUp()

        XCTAssertEqual(openLauncherCallCount, 1)
    }

    func test_stop_clearsOnOpenLauncherCallback() throws {
        let sut = HotkeyManager(
            keyboardShortcuts: HotkeyShortcutProviderMock(),
            userDefaults: try XCTUnwrap(defaults)
        )
        sut.onOpenLauncher = {}

        sut.stop()

        XCTAssertNil(sut.onOpenLauncher)
    }
}

private final class HotkeyShortcutProviderMock: HotkeyShortcutProviding {
    private var existingShortcut: KeyboardShortcuts.Shortcut?
    private var keyUpHandler: (() -> Void)?

    private(set) var setShortcutCallCount = 0

    init(existingShortcut: KeyboardShortcuts.Shortcut? = nil) {
        self.existingShortcut = existingShortcut
    }

    func getShortcut() -> KeyboardShortcuts.Shortcut? {
        existingShortcut
    }

    func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut) {
        setShortcutCallCount += 1
        existingShortcut = shortcut
    }

    func onKeyUp(_ action: @escaping () -> Void) {
        keyUpHandler = action
    }

    func triggerKeyUp() {
        keyUpHandler?()
    }
}
