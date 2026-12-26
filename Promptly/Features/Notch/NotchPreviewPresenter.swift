import AppKit
import SwiftUI

/// A child panel can scroll without making the main shelf wider or taking
/// key-window ownership away from the search field.
final class NotchPreviewPanel: NSPanel {
    private let tracking = NotchTrackingView()
    private let host = NotchShelfHostingView(rootView: AnyView(EmptyView()))

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(hover: @escaping (Bool) -> Void) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 352, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        refreshLanguage()
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshLanguage(_:)), name: .promptShelfLanguageDidChange, object: nil
        )
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        animationBehavior = .none
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.stationary, .canJoinAllSpaces, .fullScreenAuxiliary]
        tracking.onHover = hover
        contentView = tracking
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        host.frame = tracking.bounds
        tracking.addSubview(host)
    }

    @objc private func refreshLanguage(_ notification: Notification? = nil) {
        title = L10n.text("提示词预览", "Prompt Preview")
    }

    func present(_ prompt: Prompt, at frame: CGRect) {
        if self.frame != frame { setFrame(frame, display: false) }
        host.rootView = AnyView(NotchPreviewCard(prompt: prompt, size: frame.size))
    }

    func clear() {
        orderOut(nil)
        parent?.removeChildWindow(self)
        host.rootView = AnyView(EmptyView())
    }
}

struct NotchPreviewCard: View {
    let prompt: Prompt
    let size: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    static func preferredHeight(for text: String, width: CGFloat) -> CGFloat {
        // A long document fills the capped panel. Only measure the short
        // prefix needed to decide whether a scroll view is necessary.
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        let bounds = (String(text.prefix(1_200)) as NSString).boundingRect(
            with: CGSize(width: max(1, width - 38), height: 400),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: 14), .paragraphStyle: paragraph]
        )
        return min(400, max(106, ceil(bounds.height) + 78))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(verbatim: prompt.name)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("notch.preview.title")
            Divider().overlay(.white.opacity(0.12))
            ScrollView {
                Text(verbatim: prompt.content)
                    .font(.system(size: 14))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(.white.opacity(0.94))
                    .accessibilityIdentifier("notch.preview.content")
            }
            .scrollIndicators(.automatic)
            .scrollBounceBehavior(.basedOnSize)
            .id(prompt.id)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(NotchGlass(shape: RoundedRectangle(cornerRadius: 21, style: .continuous)))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("提示词预览", "Prompt Preview"))
        .opacity(appeared || reduceMotion ? 1 : 0.3)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.09)) { appeared = true }
        }
    }
}

@MainActor
final class NotchPreviewPresenter {
    private weak var shelf: NotchShelfWindow?
    private var pending: Task<Void, Never>?
    private var currentRow: String?
    private struct ScrollPause {
        var point: NSPoint
        var offset: CGFloat
        var deadline: ContinuousClock.Instant
    }
    private var scrolling: ScrollPause?
    private(set) var displayedID: String?
    private(set) var panel: NotchPreviewPanel?
    private(set) var pointerInside = false
    var onPointerChange: ((Bool) -> Void)?
    var suspended = false

    init(shelf: NotchShelfWindow) {
        self.shelf = shelf
    }

    func enter(_ prompt: Prompt, rowMidY: CGFloat, afterScroll: Bool = false) {
        guard !suspended, scrolling == nil else { return }
        pending?.cancel()
        currentRow = prompt.id
        if afterScroll {
            pending = nil
            present(prompt, rowMidY: rowMidY)
            return
        }
        let delay: UInt64 = displayedID == nil ? 80_000_000 : 24_000_000
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self, self.currentRow == prompt.id else { return }
            self.present(prompt, rowMidY: rowMidY)
        }
    }

    func leave(_ id: String) {
        guard currentRow == id else { return }
        currentRow = nil
        scheduleDismissal()
    }

    func leaveShelf() {
        if scrolling != nil { dismiss(); return }
        if let currentRow { leave(currentRow) }
    }

    func pointerMoved(to point: NSPoint) {
        scrolling?.point = point
    }

    /// A single task watches the quiet interval for each burst. AppKit may
    /// still be coasting after the last input sample.
    func resultsMoved(in list: NSScrollView, at point: NSPoint) {
        guard !suspended, !pointerInside, let document = list.documentView,
              document.frame.height > list.documentVisibleRect.height + 0.5 else { return }
        let first = scrolling == nil
        if first { dismiss() }
        scrolling = ScrollPause(
            point: point, offset: list.contentView.bounds.minY, deadline: .now + .milliseconds(95)
        )
        guard first else { return }
        pending = Task { [weak self, weak list] in
            while let deadline = self?.scrolling?.deadline {
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                guard !Task.isCancelled, let self, let latest = self.scrolling else { return }
                guard let list, list.window === self.shelf, !self.suspended else { self.dismiss(); return }
                if latest.deadline > .now { continue }
                let offset = list.contentView.bounds.minY
                if abs(offset - latest.offset) > 0.5 {
                    self.scrolling?.offset = offset
                    self.scrolling?.deadline = .now + .milliseconds(55)
                    continue
                }
                self.scrolling = nil
                self.pending = nil
                NotchPreviewAnchor.RowTrackingView.row(at: latest.point, in: list)?.enterRow(afterScroll: true)
                return
            }
        }
    }

    func dismiss() {
        pending?.cancel()
        pending = nil
        scrolling = nil
        currentRow = nil
        displayedID = nil
        if panel?.parent != nil { panel?.clear() }
        if pointerInside {
            pointerInside = false
            onPointerChange?(false)
        }
    }

    func invalidate() {
        onPointerChange = nil
        dismiss()
        panel?.close()
        panel = nil
        shelf = nil
    }

    private func present(_ prompt: Prompt, rowMidY: CGFloat) {
        guard let shelf, shelf.isVisible, shelf.frame.height >= 280, let screen = shelf.screen else {
            dismiss()
            return
        }
        func frame(_ height: CGFloat) -> CGRect {
            NotchPreviewLayout.frame(
                shelf: shelf.frame,
                rowMidY: rowMidY,
                visible: screen.visibleFrame,
                preferredHeight: height
            )
        }
        let limit = frame(400)
        guard limit.width >= 120, limit.height >= 90 else { dismiss(); return }
        let target = frame(NotchPreviewCard.preferredHeight(for: prompt.content, width: limit.width))
        let card = panel ?? NotchPreviewPanel { [weak self] inside in self?.previewHover(inside) }
        panel = card
        displayedID = prompt.id
        card.level = shelf.level
        card.present(prompt, at: target)
        if card.parent == nil { shelf.addChildWindow(card, ordered: .above) }
        if !card.isVisible { card.orderFrontRegardless() }
        if NotchDiagnostic.isEnabled {
            NotchDiagnostic.record("preview.visible", details: NotchDiagnostic.entryDetails(window: card))
        }
    }

    private func previewHover(_ inside: Bool) {
        guard displayedID != nil, inside != pointerInside else { return }
        pointerInside = inside
        onPointerChange?(inside)
        if inside {
            pending?.cancel()
        } else if currentRow == nil {
            scheduleDismissal()
        }
    }

    private func scheduleDismissal() {
        pending?.cancel()
        guard displayedID != nil, !pointerInside else { return }
        // Leave enough time to cross the small gap and scroll a long prompt.
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, let self, !self.pointerInside, self.currentRow == nil else { return }
            self.dismiss()
        }
    }
}
