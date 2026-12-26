import SwiftUI

struct MenuBarSectionHeader: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

struct MenuBarHistoryRow: View {
    let id: String
    let name: String
    let content: String
    let isCopied: Bool
    let onCopy: () -> Void

    var body: some View {
        Button(action: onCopy) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(.body)
                        .lineLimit(1)
                    Text(verbatim: content)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if isCopied {
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityIdentifier("menu.promptCopiedIndicator")
                        .foregroundStyle(.green)
                        .font(.caption)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("menu.promptRow")
        .accessibilityLabel(name)
        .accessibilityValue(isCopied ? L10n.text("已复制", "Copied") : L10n.text("可复制", "Ready to copy"))
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .draggable(id)
    }
}

struct MenuBarPromptRow<MenuContent: View>: View {
    let prompt: Prompt
    let isCopied: Bool
    let query: String?
    let onCopy: () -> Void
    private let menuContent: MenuContent

    init(
        prompt: Prompt,
        isCopied: Bool,
        query: String? = nil,
        onCopy: @escaping () -> Void,
        @ViewBuilder menuContent: () -> MenuContent
    ) {
        self.prompt = prompt
        self.isCopied = isCopied
        self.query = query
        self.onCopy = onCopy
        self.menuContent = menuContent()
    }

    var body: some View {
        Button(action: onCopy) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let query, !query.isEmpty {
                        Text(AttributedString.highlighted(prompt.name, query: query))
                            .font(.body)
                            .lineLimit(1)
                        Text(AttributedString.highlighted(prompt.content, query: query, highlightColor: .secondary))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(verbatim: prompt.name)
                            .font(.body)
                            .lineLimit(1)
                        Text(verbatim: prompt.content)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if isCopied {
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityIdentifier("menu.promptCopiedIndicator")
                        .foregroundStyle(.green)
                        .font(.caption)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("menu.promptRow")
        .accessibilityLabel(prompt.name)
        .accessibilityValue(isCopied ? L10n.text("已复制", "Copied") : L10n.text("可复制", "Ready to copy"))
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .draggable(prompt.id)
        .contextMenu { menuContent }
    }
}
