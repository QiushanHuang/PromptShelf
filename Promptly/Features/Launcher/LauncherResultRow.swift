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
        .accessibilityValue(result.prompt.isFavorite ? L10n.text("置顶", "Pinned") : "")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityAction(named: L10n.text("复制提示词", "Copy Prompt")) {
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
            .accessibilityLabel(L10n.text("复制“\(result.prompt.name)”", "Copy “\(result.prompt.name)”"))
            .help(L10n.text("复制“\(result.prompt.name)”", "Copy “\(result.prompt.name)”"))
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
                Text(verbatim: title).lineLimit(1)
                Image(systemName: "xmark").font(.caption2)
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("移除筛选“\(title)”", "Remove filter “\(title)”"))
        .accessibilityIdentifier("launcher.clearTopic")
    }
}

extension PromptScope {
    var accessibilityTitle: String {
        switch self {
        case .all: L10n.text("全部提示词", "All Prompts")
        case .pinned: L10n.text("置顶提示词", "Pinned Prompts")
        case .recent: L10n.text("最近使用", "Recent Prompts")
        }
    }

    static func countLabel(_ count: Int) -> String {
        let total = count.formatted(.number.locale(L10n.locale))
        return L10n.text("\(total) 条提示词", count == 1 ? "1 prompt" : "\(total) prompts")
    }
}

extension View {
    @MainActor
    func shelfPasteAlert(for model: LauncherViewModel) -> some View {
        alert(L10n.text("提示词已复制", "Prompt Copied"), isPresented: Binding(
            get: { model.pasteFallbackError != nil },
            set: { if !$0 { model.dismissPasteFallback() } }
        )) {
            Button(L10n.text("打开辅助功能设置", "Open Accessibility Settings")) {
                AccessibilityService.shared.openAccessibilitySettings()
            }
            Button(L10n.text("手动粘贴", "Paste Manually"), role: .cancel) { model.dismissPasteFallback() }
        } message: {
            Text(L10n.text(
                "自动粘贴需要辅助功能权限。你也可以返回原应用，按 ⌘V 粘贴。",
                "Auto-paste requires Accessibility access. You can also return to the previous app and press ⌘V."
            ))
        }
    }
}
