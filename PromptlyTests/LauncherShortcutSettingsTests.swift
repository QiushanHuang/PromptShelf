import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import XCTest
@testable import Promptly

@MainActor
final class LauncherShortcutSettingsTests: XCTestCase {
    func test_initAndRefreshNeverOverwriteConfiguredShortcut() {
        var stored: KeyboardShortcuts.Shortcut? = .init(.k, modifiers: [.control, .option])
        var writes = 0
        let settings = makeSettings(read: { stored }, write: { stored = $0; writes += 1 })
        XCTAssertEqual(settings.shortcut, stored)
        settings.refresh()
        XCTAssertEqual(writes, 0)
    }

    func test_clearPersistsDisabledChoiceAndNewModelReadsIt() {
        var stored: KeyboardShortcuts.Shortcut? = LauncherShortcutSettings.defaultShortcut
        var configured = 0
        let settings = makeSettings(read: { stored }, write: { stored = $0 }, configured: { configured += 1 })
        settings.clear()
        XCTAssertNil(stored)
        XCTAssertNil(settings.shortcut)
        XCTAssertEqual(configured, 1)
        XCTAssertNil(makeSettings(read: { stored }, write: { stored = $0 }).shortcut)
    }

    func test_restoreDefaultPersistsAndRefreshesDisplayedValue() {
        var stored: KeyboardShortcuts.Shortcut? = .init(.k, modifiers: [.command, .option])
        let settings = makeSettings(read: { stored }, write: { stored = $0 })
        settings.restoreDefault()
        XCTAssertEqual(stored, LauncherShortcutSettings.defaultShortcut)
        XCTAssertTrue(settings.isDefault)
        XCTAssertEqual(makeSettings(read: { stored }, write: { stored = $0 }).shortcut, stored)
    }

    func test_reservedDefaultLeavesCurrentShortcutUntouchedAndExplainsFailure() {
        let original = KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .option])
        var stored: KeyboardShortcuts.Shortcut? = original
        var configured = false
        let settings = makeSettings(
            read: { stored }, write: { stored = $0 }, configured: { configured = true }, reserved: { true }
        )
        settings.restoreDefault()
        XCTAssertEqual(stored, original)
        XCTAssertFalse(configured)
        XCTAssertNotNil(settings.errorMessage)
    }

    func test_recordingCallbackReflectsLibraryPersistenceWithoutASecondWrite() {
        var stored: KeyboardShortcuts.Shortcut? = LauncherShortcutSettings.defaultShortcut
        var writes = 0
        let settings = makeSettings(read: { stored }, write: { _ in writes += 1 })
        stored = .init(.j, modifiers: [.command, .control])
        settings.recorderDidChange(stored)
        XCTAssertEqual(settings.shortcut, stored)
        XCTAssertEqual(writes, 0)
    }

    func test_nativeRecorderHasRealEditableAccessibilityAndDoesNotWriteOnCreation() {
        let key = "PromptShelfRecorderTests.\(UUID().uuidString)"
        let name = KeyboardShortcuts.Name(key)
        defer { UserDefaults.standard.removeObject(forKey: "KeyboardShortcuts_" + key) }
        var changeCount = 0
        let recorder = ShortcutRecorderControl.makeRecorder(name: name) { _ in changeCount += 1 }
        XCTAssertTrue(recorder.isEditable)
        XCTAssertEqual(recorder.accessibilityIdentifier(), "settings.shortcutRecorder")
        XCTAssertEqual(recorder.accessibilityLabel(), L10n.isEnglish ? "Open Quick Panel shortcut" : "唤出面板快捷键")
        XCTAssertNil(KeyboardShortcuts.getShortcut(for: name))
        XCTAssertEqual(changeCount, 0)
    }

    func test_modifyRequestFocusesRealNativeRecorderWithoutChangingShortcut() async throws {
        let key = "PromptShelfRecorderFocus.\(UUID().uuidString)"
        let name = KeyboardShortcuts.Name(key)
        defer { UserDefaults.standard.removeObject(forKey: "KeyboardShortcuts_" + key) }
        var changeCount = 0
        let recorder = ShortcutRecorderControl.makeRecorder(name: name) { _ in changeCount += 1 }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = recorder
        window.orderFront(nil)
        defer {
            window.makeFirstResponder(nil)
            window.close()
        }
        var recordingIsActive = false
        let recordingObserver = NotificationCenter.default.addObserver(
            forName: .init("KeyboardShortcuts_recorderActiveStatusDidChange"), object: nil, queue: .main
        ) { notification in
            MainActor.assumeIsolated {
                recordingIsActive = notification.userInfo?["isActive"] as? Bool == true
            }
        }
        defer { NotificationCenter.default.removeObserver(recordingObserver) }
        let coordinator = ShortcutRecorderControl.Coordinator(lastRequest: 0)
        coordinator.requestFocus(recorder, request: 1)
        for _ in 0..<1_000 {
            if recordingIsActive && recorder.currentEditor() != nil { break }
            await Task.yield()
        }
        XCTAssertNotNil(recorder.currentEditor())
        XCTAssertTrue(recordingIsActive, "Modify must start the actual library recorder")
        XCTAssertEqual(changeCount, 0)
        XCTAssertNil(KeyboardShortcuts.getShortcut(for: name))
        window.makeFirstResponder(nil)
    }

    func test_editingNameIsIsolatedAndDoesNotSeedARealGlobalChord() {
        let name = LauncherShortcutSettings.editingName
        XCTAssertNotEqual(name.rawValue, KeyboardShortcuts.Name.openLauncher.rawValue)
        XCTAssertNil(name.defaultShortcut)
    }

    func test_defaultConflictCheckUsesEnabledSystemEntries() {
        let shortcut = LauncherShortcutSettings.defaultShortcut
        var entry: [String: Any] = [
            kHISymbolicHotKeyCode: shortcut.carbonKeyCode,
            kHISymbolicHotKeyModifiers: shortcut.carbonModifiers,
            kHISymbolicHotKeyEnabled: true
        ]
        XCTAssertTrue(DefaultShortcutAvailability.systemReservesDefault([entry]))
        entry[kHISymbolicHotKeyEnabled] = false
        XCTAssertFalse(DefaultShortcutAvailability.systemReservesDefault([entry]))
    }

    func test_defaultConflictCheckFindsImplicitShiftInNestedMenu() {
        let menu = NSMenu()
        let parent = NSMenuItem(title: "Parent", action: nil, keyEquivalent: "")
        let child = NSMenu(title: "Child")
        let item = NSMenuItem(title: "Reserved", action: nil, keyEquivalent: "P")
        item.keyEquivalentModifierMask = [.command]
        child.addItem(item)
        parent.submenu = child
        menu.addItem(parent)
        XCTAssertTrue(DefaultShortcutAvailability.menuReservesDefault(menu))
        item.keyEquivalentModifierMask = [.option]
        XCTAssertFalse(DefaultShortcutAvailability.menuReservesDefault(menu))
    }

    func test_isolatedConvenienceRecorderCannotSetTheProductionSeedMarker() throws {
        let suite = "PromptShelfShortcutMarker.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let name = KeyboardShortcuts.Name("PromptShelfIsolated.\(UUID().uuidString)")
        let settings = LauncherShortcutSettings(name: name, defaults: defaults)
        settings.recorderDidChange(.init(.k, modifiers: [.control, .option]))
        XCTAssertNil(defaults.object(forKey: LauncherShortcutSettings.didSeedDefaultKey))
        settings.clear()
        XCTAssertNil(defaults.object(forKey: LauncherShortcutSettings.didSeedDefaultKey))
    }

    func test_isolatedConvenienceRecorderPreservesExistingSeedMarkerValue() throws {
        let suite = "PromptShelfShortcutMarker.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let name = KeyboardShortcuts.Name("PromptShelfIsolated.\(UUID().uuidString)")
        let settings = LauncherShortcutSettings(name: name, defaults: defaults)
        for expected in [false, true] {
            defaults.set(expected, forKey: LauncherShortcutSettings.didSeedDefaultKey)
            settings.recorderDidChange(nil)
            settings.clear()
            XCTAssertEqual(defaults.bool(forKey: LauncherShortcutSettings.didSeedDefaultKey), expected)
        }
    }

    func test_productionRecorderCallbackMarksConfiguredOnlyInProvidedDefaults() throws {
        let suite = "PromptShelfShortcutMarker.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let originalShortcut = KeyboardShortcuts.getShortcut(for: .openLauncher)
        let originalMarker = UserDefaults.standard.object(forKey: LauncherShortcutSettings.didSeedDefaultKey) as? Bool
        let settings = LauncherShortcutSettings(name: .openLauncher, defaults: defaults)
        settings.recorderDidChange(nil)
        XCTAssertTrue(defaults.bool(forKey: LauncherShortcutSettings.didSeedDefaultKey))
        XCTAssertEqual(KeyboardShortcuts.getShortcut(for: .openLauncher), originalShortcut)
        XCTAssertEqual(UserDefaults.standard.object(forKey: LauncherShortcutSettings.didSeedDefaultKey) as? Bool,
                       originalMarker)
    }

    private func makeSettings(
        read: @escaping () -> KeyboardShortcuts.Shortcut?,
        write: @escaping (KeyboardShortcuts.Shortcut?) -> Void,
        configured: @escaping () -> Void = {},
        reserved: @escaping () -> Bool = { false }
    ) -> LauncherShortcutSettings {
        LauncherShortcutSettings(read: read, write: write, markConfigured: configured, defaultIsReserved: reserved)
    }
}
