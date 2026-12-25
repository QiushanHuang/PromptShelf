import AppKit
import DynamicNotchKit
import SwiftUI

/// Prompt retrieval uses a bounded native window instead of an always-expanded notification host.
@MainActor
final class NotchShelfPresenter: NotchEntryPresenting {
    private let settings: AppSettings
    private let viewModel: LauncherViewModel
    private var panel: NotchShelfWindow?
    private var preview: NotchPreviewPresenter?
    private var shelfInside = false
    private var hosting: NotchShelfHostingView?
    private var tracking: NotchTrackingView?
    private var geometry: NotchShelfGeometry?
    private var displayNumber: NSNumber?
    private var displayScale: CGFloat?
    private var interaction = NotchInteractionState()
    private var intentTask: Task<Void, Never>?
    private var observations: [NSObjectProtocol] = []
    private var workspaceObservations: [NSObjectProtocol] = []
    private var mouseMonitor: Any?
    private var openLibrary: (() -> Void)?
    private var rendering = false

    init(viewModel: LauncherViewModel? = nil, settings: AppSettings? = nil) {
        self.settings = settings ?? AppSettings()
        self.viewModel = viewModel ?? LauncherViewModel()
    }

    deinit {
        intentTask?.cancel()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        workspaceObservations.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    func show(onActivate: @escaping () -> Void) {
        hide()
        openLibrary = onActivate
        let panel = NotchShelfWindow()
        let tracking = NotchTrackingView(frame: NSRect(origin: .zero, size: panel.frame.size))
        tracking.wantsLayer = true
        tracking.layer?.masksToBounds = true
        let hosting = NotchShelfHostingView(rootView: AnyView(EmptyView()))
        hosting.sizingOptions = []
        hosting.frame = tracking.bounds
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.autoresizingMask = [.width, .height]
        tracking.addSubview(hosting)
        panel.contentView = tracking
        self.panel = panel
        self.hosting = hosting
        self.tracking = tracking
        let preview = NotchPreviewPresenter(shelf: panel)
        self.preview = preview
        tracking.onHover = { [weak self] inside in
            guard let self else { return }
            self.shelfInside = inside
            if !inside { self.preview?.leaveShelf() }
            self.hoverChanged(inside || self.preview?.pointerInside == true)
        }
        preview.onPointerChange = { [weak self] inside in
            guard let self else { return }
            self.hoverChanged(inside || self.shelfInside)
        }
        panel.onDismiss = { [weak self] in self?.collapse() }
        panel.onQuickCopy = { [weak self] index in self?.viewModel.copyNotchResult(at: index) }
        panel.onKey = { [weak self] key, shift in self?.handleKey(key, shift: shift) }
        viewModel.onDismiss = { [weak self] in self?.collapse() }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel else { return event }
            if self.interaction.isExpanded { self.engage() }
            return event
        }
        observeEnvironment()
        reposition()
    }

    func hide() {
        intentTask?.cancel()
        intentTask = nil
        openLibrary = nil
        preview?.invalidate()
        preview = nil
        shelfInside = false
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        workspaceObservations.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observations.removeAll()
        workspaceObservations.removeAll()
        viewModel.onDismiss = nil
        viewModel.dismiss()
        panel?.onDismiss = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        hosting = nil
        tracking = nil
        interaction = NotchInteractionState()
    }

    func configurationChanged() {
        intentTask?.cancel()
        let wasExpanded = interaction.isExpanded
        interaction.modeChanged(settings.notchActivationMode)
        if wasExpanded && !interaction.isExpanded { resetContent() }
        render()
        if interaction.pointerInside { hoverChanged(true) }
    }

    private func hoverChanged(_ inside: Bool) {
        intentTask?.cancel()
        if inside { interaction.entered() } else { interaction.exited() }
        NotchDiagnostic.record(inside ? "shelf.enter" : "shelf.exit")
        guard interaction.needsDelay(mode: settings.notchActivationMode) else { return }
        intentTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: inside ? 250_000_000 : 300_000_000)
            guard !Task.isCancelled, let self, self.openLibrary != nil else { return }
            let wasExpanded = self.interaction.isExpanded
            if inside {
                self.interaction.hoverElapsed(mode: self.settings.notchActivationMode)
            } else {
                self.interaction.exitDelayElapsed()
            }
            if self.interaction.isExpanded != wasExpanded {
                if self.interaction.isExpanded { self.prepareContent() } else { self.resetContent() }
                self.render()
            }
        }
    }

    private func engage() {
        guard !interaction.isEngaged else { return }
        intentTask?.cancel()
        let wasExpanded = interaction.isExpanded
        interaction.engage()
        if !wasExpanded { prepareContent() }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel?.allowsKeyboard = true
        panel?.orderFrontRegardless()
        panel?.makeKey()
        render()
        if NotchDiagnostic.isEnabled {
            NotchDiagnostic.record("shelf.click", details: NotchDiagnostic.entryDetails(window: panel))
        }
    }

    private func prepareContent() {
        viewModel.presentationDidOpen()
        // The first GRDB observation supplies the initial prompt and folder snapshot.
    }

    private func collapse() {
        guard !rendering, interaction.isExpanded else { return }
        intentTask?.cancel()
        interaction.dismiss()
        resetContent()
        render()
    }

    private func resetContent() {
        preview?.dismiss()
        viewModel.onDismiss = nil
        viewModel.dismiss()
        viewModel.onDismiss = { [weak self] in self?.collapse() }
    }

    private func handleKey(_ key: UInt16, shift: Bool) {
        switch key {
        case 53: collapse()
        case 125: viewModel.moveSelectionDown()
        case 126: viewModel.moveSelectionUp()
        case 36:
            if shift { viewModel.copyAndPasteSelected() } else { viewModel.copySelected() }
        default: break
        }
    }

    private func reposition(force: Bool = true) {
        guard openLibrary != nil,
              let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
                ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let next = NotchShelfGeometry(screen: screen)
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        if !force, geometry == next, displayNumber == number, displayScale == screen.backingScaleFactor { return }
        intentTask?.cancel()
        interaction.dismiss()
        resetContent()
        displayNumber = number
        displayScale = screen.backingScaleFactor
        geometry = next
        render()
        panel?.orderFrontRegardless()
    }

    private func render() {
        guard let panel, let hosting, let geometry else { return }
        rendering = true
        defer { rendering = false }
        let expanded = interaction.isExpanded
        panel.allowsKeyboard = interaction.isEngaged
        if !expanded, panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        panel.acceptsMouseMovedEvents = expanded
        panel.hasShadow = expanded
        let target = expanded ? geometry.expandedFrame : geometry.closedFrame
        // Give the full shelf its bounds before attaching its controls. Remove
        // those controls before shrinking so they never lay out at handle size.
        if expanded {
            resize(panel, to: target)
            hosting.rootView = content(geometry: geometry)
        } else {
            hosting.rootView = content(geometry: geometry)
            resize(panel, to: target)
        }
        recordSettled(expanded: expanded)
    }

    private func resize(_ panel: NSPanel, to frame: NSRect) {
        // Let AppKit draw on its normal display pass instead of synchronously
        // redrawing a transparent window during the event that opens it.
        if panel.frame != frame { panel.setFrame(frame, display: false) }
    }

    private struct EntryIdentity: Hashable {
        let width: CGFloat
        let height: CGFloat
        let native: Bool
    }

    private func content(geometry: NotchShelfGeometry) -> AnyView {
        if !interaction.isExpanded {
            let size = geometry.closedFrame.size
            let native = geometry.cameraFrame != nil
            return AnyView(NotchEntryButton(size: size, usesNotchStyle: native) { [weak self] in self?.engage() }
                .id(EntryIdentity(width: size.width, height: size.height, native: native))
                .frame(width: size.width, height: size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .background {
                    if native {
                        // Fully transparent pixels can pass through a borderless
                        // window. Keep the native hit surface barely nonzero.
                        Color.black.opacity(0.012)
                    } else {
                        NotchGlass(shape: geometry.restingShape, cap: geometry.headerHeight, idle: true)
                    }
                })
        }
        return AnyView(VStack(spacing: 0) {
            Color.clear.frame(height: geometry.headerHeight)
            NotchShelfView(
                viewModel: viewModel,
                focusSearch: interaction.isEngaged,
                onOpenLibrary: { [weak self] in
                    guard let self else { return }
                    self.openLibrary?()
                    self.collapse()
                },
                onClose: { [weak self] in self?.collapse() },
                preview: preview
            )
        }
        .frame(width: 440, height: geometry.expandedFrame.height, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(NotchGlass(
            shape: NotchShape(topCornerRadius: 8, bottomCornerRadius: 27),
            cap: geometry.headerHeight
        )))
    }

    private func recordSettled(expanded: Bool) {
        guard NotchDiagnostic.isEnabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, let panel = self.panel, self.interaction.isExpanded == expanded else { return }
            var details = NotchDiagnostic.entryDetails(window: panel)
            details["expanded"] = String(expanded)
            details["engaged"] = String(self.interaction.isEngaged)
            NotchDiagnostic.record("shelf.settled", details: details)
        }
    }

    private func observeEnvironment() {
        observations.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition(force: false) } })
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            workspaceObservations.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.collapse(); self?.reposition() }
            })
        }
        // A nonactivating panel may be key while another app remains active.
        // Dismiss engaged content on resignKey, not delayed application activation notifications.
    }
}
