import Foundation

@MainActor
protocol ClipboardHistoryRecording: AnyObject {
    func record(prompt: Prompt)
    func record(id: String, name: String, content: String)
}

@MainActor
final class ClipboardHistory: ObservableObject, ClipboardHistoryRecording {
    static let shared = ClipboardHistory()

    struct Item: Identifiable, Hashable {
        let id: String
        let name: String
        let content: String
        let copiedAt: Date
    }

    @Published private(set) var items: [Item] = []

    private let maxItems: Int
    private let now: () -> Date

    init(maxItems: Int = 10, now: @escaping () -> Date = Date.init) {
        self.maxItems = maxItems
        self.now = now
    }

    func record(prompt: Prompt) {
        record(id: prompt.id, name: prompt.name, content: prompt.content)
    }

    func record(id: String, name: String, content: String) {
        items.removeAll(where: { $0.id == id })
        items.insert(Item(id: id, name: name, content: content, copiedAt: now()), at: 0)
        if items.count > maxItems {
            items.removeLast(items.count - maxItems)
        }
    }

    #if DEBUG
    func reset() {
        items.removeAll()
    }
    #endif
}
