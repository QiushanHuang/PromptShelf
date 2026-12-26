import AppKit
import SwiftUI

struct ShelfWindowFrost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) { }
}

struct ShelfBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency {
                ShelfWindowFrost().opacity(0.30)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum ShelfPalette {
    static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.54, green: 0.83, blue: 0.70)
            : Color(red: 0.13, green: 0.39, blue: 0.30)
    }
}

private struct ShelfSearchStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let focused: Bool

    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(focused ? 0.03 : 0.055), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(
                        focused ? ShelfPalette.accent(for: scheme) : Color.primary.opacity(0.16),
                        lineWidth: focused ? 1.5 : 1
                    )
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: focused)
    }
}

extension View {
    func shelfSearchSurface(focused: Bool) -> some View { modifier(ShelfSearchStyle(focused: focused)) }
}

struct ShelfSelectionSurface: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.16) }
    let selected: Bool
    let hovered: Bool
    private var accent: Color { ShelfPalette.accent(for: scheme) }

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(selected ? accent.opacity(scheme == .dark ? 0.16 : 0.10)
                  : Color.primary.opacity(hovered ? 0.045 : 0))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? accent.opacity(0.20) : .clear, lineWidth: 0.75)
            }
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(accent).frame(width: 2, height: 18).padding(.leading, 2)
                }
            }
            .animation(motion, value: selected)
            .animation(motion, value: hovered)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ShelfActionStyle: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let prominent: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            if prominent { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
        }
    }
}

extension View {
    func shelfAction(prominent: Bool = false) -> some View { modifier(ShelfActionStyle(prominent: prominent)) }
}

struct ShelfNavigationRow: View {
    let title: String
    let icon: String
    let selected: Bool
    var depth = 0
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .frame(width: 16)
                .foregroundStyle(selected ? ShelfPalette.accent(for: scheme) : .secondary)
                .accessibilityHidden(true)
            Text(verbatim: title).lineLimit(1).fontWeight(selected ? .medium : .regular)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.leading, CGFloat(min(depth, 5)) * 8)
        .frame(height: 32)
        .contentShape(Rectangle())
        .background(ShelfSelectionSurface(selected: selected, hovered: hovered))
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

struct ShelfCopyButton: View {
    let confirmed: Bool
    let compact: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: confirmed ? "checkmark" : "doc.on.doc")
                    .contentTransition(reduceMotion ? .identity : .opacity)
                Text(confirmed ? L10n.text("已复制", "Copied") : L10n.text("复制", "Copy"))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .opacity)
                if !confirmed {
                    Image(systemName: "return")
                        .font(.system(size: 10, weight: .medium))
                        .opacity(0.9)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: compact ? 86 : 96, height: compact ? 29 : 34)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: confirmed)
            .contentShape(Rectangle())
        }
        .buttonStyle(ShelfCopyStyle())
        .accessibilityLabel(confirmed ? L10n.text("已复制", "Copied") : L10n.text("复制", "Copy"))
        .help(L10n.text("复制提示词（↵）", "Copy Prompt (↵)"))
    }
}

private struct ShelfCopyStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(scheme == .dark ? Color.black : .white)
            .background(ShelfPalette.accent(for: scheme), in: RoundedRectangle(cornerRadius: 9))
            .opacity(!isEnabled ? 0.46 : configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
