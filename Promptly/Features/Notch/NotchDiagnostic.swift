import AppKit
import Foundation
import OSLog

/// Temporary, bounded metadata for the app's own entry/launcher. Never captures prompt text or global input.
@MainActor
enum NotchDiagnostic {
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/PromptShelf", isDirectory: true)
        .appendingPathComponent("entry-events.jsonl")

    private static var writtenEvents = 0
    private static let eventLimit = 500
    private static let byteLimit = 1_048_576
    private static let logger = Logger(subsystem: "studio.qiushan.PromptShelf", category: "EntryDiagnostic")

    static var isEnabled: Bool {
        #if UI_TEST_HOST
        return false
        #else
        return UserDefaults.standard.bool(forKey: "entryDiagnosticsEnabled")
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
            && ProcessInfo.processInfo.environment["XCInjectBundleInto"] == nil
            && NSClassFromString("XCTestCase") == nil
        #endif
    }

    static func record(_ event: String, details: [String: String] = [:]) {
        guard isEnabled, writtenEvents < eventLimit else { return }
        writtenEvents += 1
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bytes = (try? manager.attributesOfItem(atPath: logURL.path)[.size] as? NSNumber)?.intValue ?? 0
            guard bytes < byteLimit else { return }
            var fields = details.reduce(into: [String: String]()) { result, item in
                result[String(item.key.prefix(80))] = String(item.value.prefix(500))
            }
            fields["event"] = String(event.prefix(120))
            let timestamp = ISO8601DateFormatter()
            timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            fields["time"] = timestamp.string(from: Date())
            fields["sequence"] = String(writtenEvents)
            fields["process"] = String(ProcessInfo.processInfo.processIdentifier)
            var data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            data.append(0x0A)
            guard bytes + data.count <= byteLimit else { return }
            if !manager.fileExists(atPath: logURL.path) { manager.createFile(atPath: logURL.path, contents: nil) }
            let handle = try FileHandle(forWritingTo: logURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } catch {
            logger.error("Entry diagnostics unavailable: \(error.localizedDescription)")
        }
    }

    static func entryDetails(window: NSWindow?, control: NSView? = nil) -> [String: String] {
        guard let window else { return ["window": "nil"] }
        var details = [
            "window": String(window.windowNumber),
            "windowFrame": NSStringFromRect(window.frame),
            "visible": String(window.isVisible),
            "onActiveSpace": String(window.isOnActiveSpace),
            "occlusionVisible": String(window.occlusionState.contains(.visible)),
            "level": String(window.level.rawValue),
            "key": String(window.isKeyWindow),
            "canBecomeKey": String(window.canBecomeKey),
            "appActive": String(NSApp.isActive),
            "opaque": String(window.isOpaque),
            "ignoresMouseEvents": String(window.ignoresMouseEvents),
            "alpha": String(describing: window.alphaValue)
        ]
        if let panel = window as? NSPanel {
            details["floatingPanel"] = String(panel.isFloatingPanel)
            details["becomesKeyOnlyIfNeeded"] = String(panel.becomesKeyOnlyIfNeeded)
        }
        if let screen = window.screen {
            details["screenFrame"] = NSStringFromRect(screen.frame)
            details["scale"] = String(describing: screen.backingScaleFactor)
        }
        if let control, control.window === window {
            details["controlFrame"] = NSStringFromRect(control.frame)
            details["controlBounds"] = NSStringFromRect(control.bounds)
            let controlRect = window.convertToScreen(control.convert(control.bounds, to: nil))
            details["controlScreenRect"] = NSStringFromRect(controlRect)
            details["controlHidden"] = String(control.isHiddenOrHasHiddenAncestor)
            details["controlAlpha"] = String(describing: control.alphaValue)
        }
        return details
    }

    static func isEntryWindow(_ eventWindow: NSWindow?, entryWindow: NSWindow?) -> Bool {
        guard let eventWindow, let entryWindow else { return false }
        return eventWindow === entryWindow
    }
}
