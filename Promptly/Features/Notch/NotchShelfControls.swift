import SwiftUI

struct NotchShelfControls: View {
    @ObservedObject var model: LauncherViewModel
    let navigation: NotchNavigation
    let canCopy: Bool
    let focus: () -> Void
    private let accent = ShelfPalette.accent(for: .dark)

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                HStack(spacing: 2) {
                    ForEach(navigation.roots) { folder in
                        let title = NotchNavigation.displayTitle(for: folder)
                        rootButton(title: NotchNavigation.shortTitle(for: folder), id: folder.id)
                            .accessibilityLabel(title)
                            .help(title)
                    }
                    rootButton(title: L10n.text("全库", "All"), id: nil)
                }
                .padding(2)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.text("提示词范围", "Prompt Scope"))
                .accessibilityIdentifier("notch.scope")
                Spacer(minLength: 0)
                scopeButton(.pinned)
                scopeButton(.recent)
                if canCopy {
                    ShelfCopyButton(
                        confirmed: model.showCopyConfirmation, compact: true, action: model.copySelected
                    )
                    .disabled(model.isSearching || model.selectedResult == nil)
                    .accessibilityIdentifier("notch.copy")
                    .padding(.leading, 4)
                }
            }
            .frame(height: 30)
            if !navigation.topics.isEmpty {
                topics
            }
        }
        .buttonStyle(.plain)
    }

    private func rootButton(title: String, id: String?) -> some View {
        let active = navigation.rootID == id
        return Button {
            model.selectNotchRoot(id)
            focus()
        } label: {
            Text(verbatim: title)
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(active ? .white : .white.opacity(0.72))
                .padding(.horizontal, L10n.isEnglish ? 10 : 13)
                .frame(height: 26)
                .background(.white.opacity(active ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("notch.root.\(id ?? "all")")
    }

    private func scopeButton(_ scope: PromptScope) -> some View {
        let active = model.scope == scope
        return Button {
            model.selectNotchScope(active ? .all : scope)
            focus()
        } label: {
            Image(systemName: active ? scope.symbol + ".fill" : scope.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? accent : Color.white.opacity(0.78))
                .frame(width: 29, height: 28)
                .background(accent.opacity(active ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(scope.title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("notch.scope.\(scope.rawValue)")
        .help(active ? L10n.text("取消筛选", "Clear Filter") : scope.filterHelp)
    }

    private var topics: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    topicButton(nil)
                    ForEach(navigation.topics) { topic in topicButton(topic) }
                }
            }
            .scrollIndicators(.never)
            .onChange(of: navigation.rootID) {
                proxy.scrollTo("all", anchor: .leading)
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("按用途筛选", "Filter by Topic"))
    }

    private func topicButton(_ topic: NotchTopic?) -> some View {
        let active = topic?.id == navigation.topicID
        let title = topic?.displayTitle ?? L10n.text("全部", "All")
        return Button {
            model.selectNotchTopic(active ? nil : topic?.id)
            focus()
        } label: {
            Text(verbatim: topic?.shortTitle ?? title)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(active ? accent : .white.opacity(0.76))
                .padding(.horizontal, L10n.isEnglish ? 7 : 10)
                .frame(height: 24)
                .background(accent.opacity(active ? 0.15 : 0), in: Capsule())
                .contentShape(Rectangle())
        }
        .id(topic?.id ?? "all")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityLabel(title)
        .accessibilityIdentifier("notch.topic.\(topic?.id ?? "all")")
        .help(title)
    }
}

struct NotchResultRow: View {
    let result: SearchResult
    let index: Int
    let selected: Bool
    let query: String
    let enabled: Bool
    let select: () -> Void
    let copy: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let accent = ShelfPalette.accent(for: .dark)
    private var identifier: String { "notch.result." + result.id }

    var body: some View {
        let prompt = result.prompt
        let tags = prompt.tags
        let english = tags.contains { $0 == "英文" || $0 == "English" }
        let code = tags.first.flatMap { $0.range(of: "^[A-Z][0-9]+$", options: .regularExpression) == nil ? nil : $0 }
        return HStack(spacing: 4) {
            Button(action: select) {
                HStack(spacing: 7) {
                    if prompt.isFavorite {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(accent)
                    }
                    Text(AttributedString.highlighted(prompt.name, query: query, highlightColor: accent))
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(Color.white.opacity(selected ? 1 : 0.9))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let code { Text(verbatim: code) }
                    if english { Text(verbatim: "EN").foregroundStyle(accent) }
                }
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.66))
                .padding(.leading, 11)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(prompt.name)
            .accessibilityValue([
                prompt.isFavorite ? L10n.text("置顶", "Pinned") : nil,
                english ? L10n.text("英文正文", "English content") : nil,
                code
            ].compactMap { $0 }.joined(separator: L10n.text("，", ", ")))
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityAction(named: L10n.text("复制提示词", "Copy Prompt")) { if enabled { copy() } }
            .accessibilityHint(LauncherResultRow.excerpt(from: prompt.content, query: query))
            copyButton
        }
        .buttonStyle(.plain)
        .background(ShelfSelectionSurface(selected: selected, hovered: hovered))
        .onHover { hovered = $0 }
    }

    private var copyButton: some View {
        Button(action: copy) {
            Group {
                if hovered || index >= 5 {
                    Image(systemName: "doc.on.doc").font(.system(size: 12))
                } else {
                    Text("⌘\(index + 1)").font(.system(size: 11, weight: .medium, design: .rounded))
                }
            }
            .foregroundStyle(hovered ? accent : Color.white.opacity(0.59))
            .frame(width: 35, height: 26)
            .background(.white.opacity(hovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: hovered)
        }
        .padding(.trailing, 3)
        .disabled(!enabled)
        .help(index < 5 ? L10n.text("复制（⌘\(index + 1)）", "Copy (⌘\(index + 1))") : L10n.text("复制", "Copy"))
        .accessibilityLabel(L10n.text("复制“\(result.prompt.name)”", "Copy “\(result.prompt.name)”"))
        .accessibilityIdentifier(identifier + ".copy")
    }
}

private extension PromptScope {
    var filterHelp: String {
        switch self {
        case .all: L10n.text("查看全部", "Show All")
        case .pinned: L10n.text("只看置顶", "Show Pinned Prompts Only")
        case .recent: L10n.text("只看最近使用", "Show Recent Prompts Only")
        }
    }
}
