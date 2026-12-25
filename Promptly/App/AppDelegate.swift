import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let reopenHandler: @MainActor () -> Void

    override convenience init() {
        self.init(reopenHandler: { AppLifecycleBridge.shared.reopen() })
    }

    init(reopenHandler: @escaping @MainActor () -> Void) {
        self.reopenHandler = reopenHandler
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if UI_TEST_HOST
        guard let settings = UITestHostContext.shared.settings,
              UITestHostContext.shared.configuration != nil else {
            fatalError("The UI-test host requires an isolated launch context")
        }
        NSApp.setActivationPolicy(.regular)
        settings.appearance.apply()
        if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
            UITestHostWindowPresenter.shared.show()
        }
        return
        #endif

        // Promptly defaults to a menu-bar utility (no Dock icon). Users may opt into a Dock icon.
        let showInDock = UserDefaults.standard.bool(forKey: "showInDock")
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)

        // Sync appearance early, before any windows are shown
        syncInitialAppearance()
        openLibraryOnFirstLaunch()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppLifecycleBridge.shared.canQuit() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Notify AppState to perform graceful cleanup
        NotificationCenter.default.post(name: .appWillTerminate, object: nil)
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        NotchDiagnostic.record("application.reopen")
        reopenHandler()
        return false
    }

    private func syncInitialAppearance() {
        let appearanceRaw = UserDefaults.standard.string(forKey: "appearance") ?? "system"

        switch appearanceRaw {
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil
        }
    }

    private func openLibraryOnFirstLaunch() {
        FirstLaunchGuidePolicy.presentLibraryIfNeeded(
            settings: AppSettings(), environment: ProcessInfo.processInfo.environment, openLibrary: reopenHandler
        )
    }

}

enum FirstLaunchGuidePolicy {
    @MainActor
    static func presentLibraryIfNeeded(
        settings: AppSettings,
        environment: [String: String],
        openLibrary: () -> Void
    ) {
        guard shouldPresent(
            hasCompletedGuide: settings.hasCompletedFirstLaunchGuide, arguments: [], environment: environment
        ) else { return }
        settings.completeFirstLaunchGuide()
        openLibrary()
    }

    static func shouldPresent(
        hasCompletedGuide: Bool,
        arguments: [String],
        environment: [String: String]
    ) -> Bool {
        guard !hasCompletedGuide else { return false }
        guard !arguments.contains("-ui-testing") else { return false }
        return environment["XCTestConfigurationFilePath"] == nil
    }
}

@MainActor
final class FirstLaunchGuideWindowDelegate: NSObject, NSWindowDelegate {
    private let complete: () -> Void
    private let releaseWindow: () -> Void
    private var hasCompleted = false

    init(complete: @escaping () -> Void, releaseWindow: @escaping () -> Void) {
        self.complete = complete
        self.releaseWindow = releaseWindow
    }

    func windowWillClose(_ notification: Notification) {
        guard !hasCompleted else { return }
        hasCompleted = true
        complete()
        releaseWindow()
    }
}

@MainActor
final class AppLifecycleBridge {
    static let shared = AppLifecycleBridge()
    private var reopenHandler: (() -> Void)?
    private var quitApproval: (() -> Bool)?

    func configure(reopenHandler: @escaping () -> Void, canQuit: (() -> Bool)? = nil) {
        self.reopenHandler = reopenHandler
        quitApproval = canQuit
    }

    func canQuit() -> Bool { quitApproval?() ?? true }

    func reopen() {
        reopenHandler?()
    }
}
