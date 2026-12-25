import AppKit

@MainActor
enum NetworkLink {
    static func open(_ value: String?) {
        guard let value, let url = URL(string: value),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil else { return }
        NSWorkspace.shared.open(url)
    }
}
