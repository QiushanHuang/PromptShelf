import AppKit

@MainActor
protocol ClipboardProviding {
    func copy(_ text: String)
    func currentString() -> String?
}

@MainActor
final class ClipboardManager: ClipboardProviding {
    static let shared = ClipboardManager()

    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func currentString() -> String? {
        pasteboard.string(forType: .string)
    }
}
