import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts

/// Programmatic reset cannot invoke the recorder's private validation path.
/// Check the same OS shortcut registry and the app menu before restoring the known default.
@MainActor
enum DefaultShortcutAvailability {
    static func isUnavailable() -> Bool {
        var shortcuts: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&shortcuts) == noErr,
              let entries = shortcuts?.takeRetainedValue() as? [[String: Any]] else { return true }
        return systemReservesDefault(entries) || NSApp.mainMenu.map(menuReservesDefault) == true
    }

    static func systemReservesDefault(_ entries: [[String: Any]]) -> Bool {
        entries.contains { entry in
            guard entry[kHISymbolicHotKeyEnabled] as? Bool == true,
                  let code = entry[kHISymbolicHotKeyCode] as? Int,
                  let modifiers = entry[kHISymbolicHotKeyModifiers] as? Int else { return false }
            return KeyboardShortcuts.Shortcut(carbonKeyCode: code, carbonModifiers: modifiers)
                == LauncherShortcutSettings.defaultShortcut
        }
    }

    static func menuReservesDefault(_ menu: NSMenu) -> Bool {
        for item in menu.items {
            var modifiers = item.keyEquivalentModifierMask
            if item.keyEquivalent.lowercased() != item.keyEquivalent { modifiers.insert(.shift) }
            if item.keyEquivalent.lowercased() == "p", modifiers == [.command, .shift] { return true }
            if let submenu = item.submenu, menuReservesDefault(submenu) { return true }
        }
        return false
    }
}
