import AppKit
import SwiftUI

@MainActor
protocol LauncherWindowing: AnyObject {
    var isVisible: Bool { get }
    var isOnActiveSpace: Bool { get }
    var isOccluded: Bool { get }
    var frame: NSRect { get }
    var contentView: NSView? { get set }

    var onEscape: (() -> Void)? { get set }
    var onArrowUp: (() -> Void)? { get set }
    var onArrowDown: (() -> Void)? { get set }
    var onCommandE: (() -> Void)? { get set }
    var onShiftReturn: (() -> Void)? { get set }
    var onResignKey: (() -> Void)? { get set }

    func prepareForPresentation()
    func orderFrontRegardless()
    func makeKey()
    func orderOut(_ sender: Any?)
    func setFrameOrigin(_ point: CGPoint)
}

extension LauncherWindow: LauncherWindowing { }

@MainActor
protocol LauncherCoordinating: AnyObject {
    func toggle()
    func configure(searchEngine: SearchEngine, promptRepo: PromptRepository, settings: AppSettings)
    func show()
    func show(context: PromptLookupContext)
    func hide()
    func cleanup()
}

extension LauncherCoordinating {
    func show(context: PromptLookupContext) { show() }
}

@MainActor
final class LauncherCoordinator: LauncherCoordinating {
    typealias LauncherWindowFactory = (AnyView) -> any LauncherWindowing
    typealias ActiveScreenProvider = () -> NSScreen?
    typealias PromptEditorOpener = (Prompt) -> Void
    typealias ViewModelFactory = (SearchEngine, PromptRepository, AppSettings) -> LauncherViewModel

    private let windowFactory: LauncherWindowFactory
    private let activeScreenProvider: ActiveScreenProvider
    private let promptEditorOpener: PromptEditorOpener
    private let viewModelFactory: ViewModelFactory

    private var window: (any LauncherWindowing)?
    private var viewModel: LauncherViewModel?
    private var searchEngine: SearchEngine?
    private var promptRepo: PromptRepository?
    private var settings: AppSettings?
    private var isDismissing = false

    init(
        windowFactory: LauncherWindowFactory? = nil,
        activeScreenProvider: ActiveScreenProvider? = nil,
        promptEditorOpener: PromptEditorOpener? = nil,
        viewModelFactory: ViewModelFactory? = nil
    ) {
        self.windowFactory = windowFactory ?? { rootView in
            LauncherWindow(rootView: rootView)
        }
        self.activeScreenProvider = activeScreenProvider ?? {
            LauncherCoordinator.resolveActiveScreen()
        }
        self.promptEditorOpener = promptEditorOpener ?? { prompt in
            WindowOpener.openPromptEditor(route: .edit(promptId: prompt.id))
        }
        self.viewModelFactory = viewModelFactory ?? { searchEngine, promptRepo, settings in
            LauncherViewModel(searchEngine: searchEngine, promptRepo: promptRepo, settings: settings)
        }
    }

    func toggle() {
        if let window, window.isVisible, window.isOnActiveSpace, !window.isOccluded {
            hide()
        } else {
            show()
        }
    }

    func configure(searchEngine: SearchEngine, promptRepo: PromptRepository, settings: AppSettings) {
        self.searchEngine = searchEngine
        self.promptRepo = promptRepo
        self.settings = settings
    }

    func show() { present(context: nil) }

    func show(context: PromptLookupContext) { present(context: context) }

    private func present(context: PromptLookupContext?) {
        NotchDiagnostic.record("launcher.show.request", details: ["appActive": String(NSApp.isActive)])
        let window = getOrCreateWindow()
        if !window.isVisible, let screen = activeScreenProvider() {
            center(window: window, on: screen)
        }

        if let context { viewModel?.applyLookupContext(context) }
        viewModel?.presentationDidOpen()
        // LauncherView starts one observation when the window becomes visible.
        // Its first value reloads both the folder tree and the selected scope.
        window.prepareForPresentation()
        window.orderFrontRegardless()
        window.makeKey()
        guard NotchDiagnostic.isEnabled else { return }
        recordWindowState("launcher.show.immediate")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.recordWindowState("launcher.show.settled")
        }
    }

    func showBelowNotch() {
        show()
        guard let window, let screen = activeScreenProvider() else { return }
        let frame = screen.visibleFrame
        window.setFrameOrigin(CGPoint(
            x: frame.midX - window.frame.width / 2,
            y: max(frame.minY, min(frame.maxY, NotchShelfGeometry(screen: screen).closedFrame.minY)
                   - window.frame.height - 12)
        ))
    }

    func hide() {
        guard !isDismissing else { return }
        isDismissing = true
        defer { isDismissing = false }
        NotchDiagnostic.record("launcher.hide.request")
        window?.orderOut(nil)
    }

    func cleanup() {
        viewModel?.cleanup()
        viewModel = nil
        window?.onResignKey = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
    }

    private func recordWindowState(_ event: String) {
        guard let window else { return }
        var details = ["visible": String(window.isVisible), "frame": NSStringFromRect(window.frame),
                       "appActive": String(NSApp.isActive), "appHidden": String(NSApp.isHidden),
                       "activeSpace": String(window.isOnActiveSpace), "occluded": String(window.isOccluded)]
        if let native = window as? NSWindow {
            details["key"] = String(native.isKeyWindow)
            details["window"] = String(native.windowNumber)
            details["alpha"] = String(describing: native.alphaValue)
            details["miniaturized"] = String(native.isMiniaturized)
            details["level"] = String(native.level.rawValue)
        }
        NotchDiagnostic.record(event, details: details)
    }

    // MARK: - Private

    private func getOrCreateWindow() -> any LauncherWindowing {
        if let window {
            return window
        }

        guard let searchEngine, let promptRepo, let settings else {
            preconditionFailure("LauncherCoordinator must be configured before use")
        }
        let viewModel = viewModelFactory(searchEngine, promptRepo, settings)
        viewModel.onDismiss = { [weak self] in
            self?.hide()
        }
        viewModel.onEditPrompt = { [promptEditorOpener] prompt in
            promptEditorOpener(prompt)
        }

        self.viewModel = viewModel

        let view = LauncherView(viewModel: viewModel)
        let window = windowFactory(AnyView(view))

        // Wire keyboard callbacks
        window.onEscape = { [weak self] in self?.hide() }
        window.onArrowUp = { [weak viewModel] in viewModel?.moveSelectionUp() }
        window.onArrowDown = { [weak viewModel] in viewModel?.moveSelectionDown() }
        window.onCommandE = { [weak viewModel] in viewModel?.editSelected() }
        window.onShiftReturn = { [weak viewModel] in viewModel?.copyAndPasteSelected() }
        window.onResignKey = { [weak self] in self?.hide() }

        self.window = window
        return window
    }

    private static func resolveActiveScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { screen in
            NSMouseInRect(mouseLocation, screen.frame, false)
        }) {
            return screen
        }

        if let main = NSScreen.main {
            return main
        }

        if let first = NSScreen.screens.first {
            return first
        }

        return nil
    }

    private func center(window: any LauncherWindowing, on screen: NSScreen) {
        let screenFrame = screen.visibleFrame
        let windowSize = window.frame.size

        let origin = CGPoint(
            x: screenFrame.midX - (windowSize.width / 2),
            y: screenFrame.midY - (windowSize.height / 2)
        )

        window.setFrameOrigin(origin)
    }
}
