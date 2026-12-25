import SwiftUI

/// Shared between the search panel and the shelf. Keep the copy action separate
/// from row selection so a pointer can copy a different result in one click.
struct LauncherResultRow: View {
    let result: SearchResult
    let isSelected: Bool
    let query: String
    let identifier: String
    let compact: Bool
    let canCopy: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void

    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 3) {
                Text(AttributedString.highlighted(result.prompt.name, query: query, highlightColor: accent))
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                Text(AttributedString.highlighted(excerpt, query: query, highlightColor: accent))
                    .font(.system(size: 12))
                    .foregroundStyle(compact ? Color.white.opacity(0.74) : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12)
            .padding(.trailing, 36)
            .frame(height: compact ? 44 : 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(result.prompt.name)
        .accessibilityValue(result.prompt.isFavorite ? "置顶" : "")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityAction(named: "复制提示词") {
            if canCopy { onCopy() }
        }
        .overlay(alignment: .trailing) { accessory.padding(.trailing, 4) }
        .background(ShelfSelectionSurface(selected: isSelected, hovered: hovered))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
    }

    @ViewBuilder private var accessory: some View {
        if hovered && canCopy {
            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
                    .frame(width: 28, height: 28)
                    .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(identifier).copy")
            .accessibilityLabel("复制“\(result.prompt.name)”")
            .help("复制“\(result.prompt.name)”")
            .transition(.opacity)
        } else if result.prompt.isFavorite {
            Image(systemName: "pin.fill")
                .font(.system(size: 11))
                .foregroundStyle(accent)
                .frame(width: 28)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }

    private var accent: Color { ShelfPalette.accent(for: scheme) }

    private var excerpt: String {
        Self.excerpt(from: result.prompt.content, query: query)
    }

    static func excerpt(from content: String, query: String) -> String {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let match = term.isEmpty ? nil : content.range(of: term, options: [.caseInsensitive, .diacriticInsensitive])
        let start = match.flatMap {
            content.index($0.lowerBound, offsetBy: -8, limitedBy: content.startIndex)
        } ?? content.startIndex
        let slice = content[start...].prefix(160)
        let text = slice.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return start == content.startIndex ? text : "…" + text
    }
}

struct LauncherTopicFilter: View {
    let title: String
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: 4) {
                Text(title).lineLimit(1)
                Image(systemName: "xmark").font(.caption2)
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("移除筛选“\(title)”")
        .accessibilityIdentifier("launcher.clearTopic")
    }
}
