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
    private var backdrop: NSHostingView<AnyView>?
    private let motion = NotchShelfMotion()
    private let reduceMotion: () -> Bool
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

    init(
        viewModel: LauncherViewModel? = nil,
        settings: AppSettings? = nil,
        reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    ) {
        self.reduceMotion = reduceMotion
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
        hosting.wantsLayer = true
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
        panel.rowPreview = preview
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
        panel.onQuickCopy = { [weak self] index in
            guard let self, self.interaction.isExpanded else { return }
            self.viewModel.copyNotchResult(at: index)
        }
        panel.onKey = { [weak self] key, shift in self?.handleKey(key, shift: shift) }
        // A paste must hand focus back to the destination app synchronously.
        viewModel.onDismiss = { [weak self] in self?.collapse(animated: false) }
        viewModel.onCopyDismiss = { [weak self] in self?.collapse() }
        startMonitoringClicks(on: panel)
        observeEnvironment()
        reposition()
    }

    private func startMonitoringClicks(on panel: NotchShelfWindow) {
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel else { return event }
            if self.motion.isClosing {
                if let geometry = self.geometry,
                   geometry.closedFrame.contains(panel.convertPoint(toScreen: event.locationInWindow)) {
                    self.engage()
                }
                return nil
            }
            if self.interaction.isExpanded { self.engage() }
            return event
        }
    }

    func hide() {
        motion.cancel()
        backdrop?.removeFromSuperview()
        backdrop = nil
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
        viewModel.onCopyDismiss = nil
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
        interaction.modeChanged(settings.notchActivationMode)
        render(animated: false)
        if interaction.pointerInside { hoverChanged(true) }
    }

    private func hoverChanged(_ inside: Bool) {
        intentTask?.cancel()
        if inside { interaction.entered() } else { interaction.exited() }
        NotchDiagnostic.record(inside ? "shelf.enter" : "shelf.exit")
        guard interaction.needsDelay(mode: settings.notchActivationMode) else { return }
        if inside && motion.isClosing {
            interaction.hoverElapsed(mode: settings.notchActivationMode)
            if interaction.isExpanded { prepareContent(); render() }
            return
        }
        let delay = inside ? settings.notchMotion.hoverDelay : 260
        intentTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, let self, self.openLibrary != nil else { return }
            let wasExpanded = self.interaction.isExpanded
            if inside {
                self.interaction.hoverElapsed(mode: self.settings.notchActivationMode)
            } else {
                self.interaction.exitDelayElapsed()
            }
            if self.interaction.isExpanded != wasExpanded {
                if self.interaction.isExpanded { self.prepareContent() }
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

    private func collapse(animated: Bool = true) {
        guard !rendering, interaction.isExpanded else { return }
        intentTask?.cancel()
        interaction.dismiss()
        render(animated: animated)
    }

    private func resetContent() {
        preview?.dismiss()
        viewModel.onDismiss = nil
        viewModel.dismiss()
        viewModel.onDismiss = { [weak self] in self?.collapse(animated: false) }
    }

    private func handleKey(_ key: UInt16, shift: Bool) {
        guard interaction.isExpanded else { return }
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
        displayNumber = number
        displayScale = screen.backingScaleFactor
        geometry = next
        render(animated: false)
        panel?.orderFrontRegardless()
    }
}

extension NotchShelfPresenter {
    private func render(animated: Bool = true) {
        guard let panel, let hosting, let tracking, let geometry else { return }
        rendering = true
        defer { rendering = false }
        let expanded = interaction.isExpanded
        panel.allowsKeyboard = interaction.isEngaged
        panel.isShelfExpanded = expanded
        preview?.suspended = !expanded
        let preferences = settings.notchMotion
        let moves = animated && !reduceMotion() && preferences.preset != .off
        if !moves { motion.cancel() }

        if expanded {
            let starting = backdrop == nil || motion.isClosing
            // One native resize. The housing is always laid out at full size,
            // even while the mask only reveals the first few points.
            resize(panel, to: geometry.expandedFrame)
            if backdrop == nil { mountGlass(geometry, in: tracking, below: hosting) }
            hosting.rootView = content(geometry: geometry)
            guard starting, moves else {
                if motion.target == nil { finishOpening() }
                return
            }
        } else {
            // A cached full-size AppKit shadow must not float below a shrinking mask.
            panel.hasShadow = false
            preview?.dismiss()
            guard moves, backdrop != nil else { finishClosing(); return }
        }

        guard let surface = tracking.layer, let foreground = hosting.layer else {
            if expanded { finishOpening() } else { finishClosing() }
            return
        }
        motion.transition(
            surface: surface,
            foreground: foreground,
            geometry: geometry,
            parameters: preferences.parameters,
            opening: expanded
        ) { [weak self] in
            guard let self, self.interaction.isExpanded == expanded else { return }
            if expanded { self.finishOpening() } else { self.finishClosing() }
        }
        recordSettled(expanded: expanded)
    }

    private func mountGlass(_ geometry: NotchShelfGeometry, in tracking: NSView, below hosting: NSView) {
        let glass = NotchGlass(
            shape: NotchShape(topCornerRadius: 8, bottomCornerRadius: 27),
            cap: geometry.headerHeight
        )
        let host = NSHostingView(rootView: AnyView(glass))
        host.sizingOptions = []
        host.frame = tracking.bounds
        host.appearance = NSAppearance(named: .darkAqua)
        host.autoresizingMask = [.width, .height]
        tracking.addSubview(host, positioned: .below, relativeTo: hosting)
        backdrop = host
    }

    private func finishOpening() {
        panel?.hasShadow = true
        panel?.invalidateShadow()
    }

    private func finishClosing() {
        guard let panel, let geometry, let hosting else { return }
        if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        panel.hasShadow = false
        backdrop?.removeFromSuperview()
        backdrop = nil
        // Clearing results earlier would flash the empty state during the fold.
        if panel.frame != geometry.closedFrame || viewModel.notchNavigation != nil { resetContent() }
        hosting.rootView = content(geometry: geometry)
        resize(panel, to: geometry.closedFrame)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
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
        workspaceObservations.append(center.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.motion.target != nil, self.reduceMotion() else { return }
                self.render(animated: false)
            }
        })
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            workspaceObservations.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reposition() }
            })
        }
        // A nonactivating panel may be key while another app remains active.
        // Dismiss engaged content on resignKey, not delayed application activation notifications.
    }
}
