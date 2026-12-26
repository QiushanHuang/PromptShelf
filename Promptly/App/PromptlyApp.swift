import AppKit
import SwiftUI

@main
struct PromptlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState: AppState
    @StateObject private var menuBarViewModel: MenuBarViewModel
    @StateObject private var menuBarDeletionController: MenuBarDeletionController
    @Environment(\.openWindow) private var openWindow
    init() {
        #if UI_TEST_HOST
        let (appState, testConfiguration) = Self.makeUITestAppState()
        let menuBarDependencies = MenuBarDependencies.uiTest(appState: appState)
        #else
        let settings = AppSettings()
        L10n.apply(settings.language)
        let appState = AppState(settings: settings)
        let menuBarDependencies = MenuBarDependencies.live(appState: appState)
        #endif
        _appState = StateObject(wrappedValue: appState)
        _menuBarViewModel = StateObject(wrappedValue: menuBarDependencies.viewModel)
        _menuBarDeletionController = StateObject(wrappedValue: menuBarDependencies.deletionController)
        #if UI_TEST_HOST
        if let testConfiguration {
            UITestHostContext.shared.configure(settings: appState.settings, configuration: testConfiguration)
            if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
                UITestHostWindowPresenter.shared.configure(
                    appState: appState,
                    viewModel: menuBarDependencies.viewModel,
                    deletionController: menuBarDependencies.deletionController,
                    configuration: testConfiguration
                )
            }
        }
        #endif
        #if !UI_TEST_HOST
        WindowOpener.registerWorkspace { [weak appState] route in appState?.workspace.show(presentation: route) }
        AppLifecycleBridge.shared.configure(
            reopenHandler: { [weak appState] in appState?.workspace.show() },
            canQuit: { [weak appState] in appState?.workspace.canQuit() ?? true }
        )
        #endif
    }

    var body: some Scene {
        #if UI_TEST_HOST
        uiTestingScene
        #else
        productionScenes
        #endif
    }

    @SceneBuilder
    private var productionScenes: some Scene {
        MenuBarExtra {
            LauncherView(viewModel: LauncherViewModel(
                searchEngine: appState.searchEngine,
                promptRepo: appState.promptRepo,
                settings: appState.settings
            ))
            .onAppear {
                syncAppearance()
                WindowOpener.register(openWindow)
            }
        } label: {
            Image(systemName: "text.bubble.fill")
                .accessibilityLabel("PromptShelf")
                .onAppear { WindowOpener.register(openWindow) }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(
                settings: appState.settings,
                promptRepo: appState.promptRepo,
                folderRepo: appState.folderRepo
            )
            .environmentObject(appState)
        }

        WindowGroup(L10n.text("提示词编辑", "Prompt Editor"), for: PromptEditorRoute.self) { route in
            PromptEditorWindow(route: route.wrappedValue)
                .environmentObject(appState)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 560, height: 560)

        Window(L10n.text("管理分类", "Manage Folders"), id: "folder-management") {
            FolderManagementView(
                folderRepo: appState.folderRepo,
                promptRepo: appState.promptRepo
            )
        }
        .windowResizability(.contentSize)

        WindowGroup(L10n.text("分类编辑", "Folder Editor"), for: FolderEditorRoute.self) { route in
            FolderEditorWindow(route: route.wrappedValue)
                .environmentObject(appState)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 420, height: 220)
    }

    #if UI_TEST_HOST
    private var uiTestingScene: some Scene {
        MenuBarExtra("Promptly UI Test Host", systemImage: "checkmark.circle") {
            EmptyView()
        }
        .menuBarExtraStyle(.window)
    }
    #endif

    private func syncAppearance() {
        appState.settings.appearance.apply()
    }

    #if UI_TEST_HOST
    private static func makeUITestAppState() -> (AppState, UITestLaunchConfiguration?) {
        let configuration = UITestLaunchConfiguration.active
        if ProcessInfo.processInfo.arguments.contains("-ui-testing"), configuration == nil {
            fatalError("UI-test launches require a non-empty -ui-testing-id")
        }
        let defaults: UserDefaults?
        if let configuration {
            do {
                try configuration.prepareCleanState()
                if configuration.seed == .standard {
                    try DatabaseManager.shared.seedStandardUITestFixture()
                }
            } catch {
                fatalError("Failed to prepare isolated UI-test state: \(error)")
            }
            guard let testDefaults = UserDefaults(suiteName: configuration.defaultsSuiteName) else {
                fatalError("Failed to create isolated UI-test defaults")
            }
            defaults = testDefaults
        } else {
            defaults = nil
        }
        let settings = defaults.map(AppSettings.init(userDefaults:)) ?? AppSettings()
        L10n.apply(settings.language)
        let appState = AppState(
            settings: settings,
            hotkeys: defaults.map {
                HotkeyManager(keyboardShortcuts: UITestKeyboardShortcutsProvider(), userDefaults: $0)
            }
        )
        return (appState, configuration)
    }
    #endif

}

#if UI_TEST_HOST
@MainActor
final class UITestHostContext {
    static let shared = UITestHostContext()
    private(set) var settings: AppSettings?
    private(set) var configuration: UITestLaunchConfiguration?

    func configure(settings: AppSettings, configuration: UITestLaunchConfiguration) {
        self.settings = settings
        self.configuration = configuration
    }
}

@MainActor
final class UITestHostWindowPresenter {
    static let shared = UITestHostWindowPresenter()
    private var librarySurface = false
    private var rootView: AnyView?
    private var window: NSWindow?

    func configure(
        appState: AppState,
        viewModel: MenuBarViewModel,
        deletionController: MenuBarDeletionController,
        configuration: UITestLaunchConfiguration
    ) {
        librarySurface = configuration.surface == .library
        let view: AnyView
        switch configuration.surface {
        case .library:
            view = AnyView(LauncherView(viewModel: LauncherViewModel(
                searchEngine: appState.searchEngine,
                promptRepo: appState.promptRepo,
                settings: appState.settings
            )))
        case .menu:
            view = AnyView(
                MenuBarView(viewModel: viewModel, deletionController: deletionController)
                    .frame(width: 300, height: 440)
                    .environmentObject(appState)
            )
        case .settingsGeneral:
            view = AnyView(GeneralSettingsView(settings: appState.settings).environmentObject(appState))
        case .settingsShortcuts:
            view = AnyView(
                HotkeySettingsView()
                    .environmentObject(appState)
            )
        case .settingsData:
            view = AnyView(DataSettingsView(
                promptRepo: appState.promptRepo,
                folderRepo: appState.folderRepo
            ).environmentObject(appState))
        case .newPrompt:
            view = AnyView(PromptEditorWindow(route: .new).environmentObject(appState))
        case .editSeedPrompt:
            view = AnyView(PromptEditorWindow(
                route: .edit(promptId: "ui-seed-prompt")
            ).environmentObject(appState))
        case .folderManagement:
            view = AnyView(FolderManagementView(folderRepo: appState.folderRepo, promptRepo: appState.promptRepo))
        case .newFolder:
            view = AnyView(FolderEditorWindow(route: .new).environmentObject(appState))
        }
        rootView = view
    }

    func show() {
        guard let rootView else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: librarySurface ? 820 : 500, height: librarySurface ? 500 : 540),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Promptly UI Tests"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: rootView)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }
}

struct UITestLaunchConfiguration: Equatable {
    enum Seed: Equatable { case none, standard }
    enum FailureFixture: String, Equatable {
        case search, observation, mutation, deletion
    }
    enum Surface: String, Equatable {
        case library, menu, settingsGeneral, settingsShortcuts, settingsData
        case newPrompt, editSeedPrompt, newFolder, folderManagement
    }

    let identifier: String
    let shouldReset: Bool
    let seed: Seed
    let failureFixture: FailureFixture?
    let surface: Surface

    static var current: Self? { parse(arguments: ProcessInfo.processInfo.arguments) }

    static var active: Self? {
        resolveActive(
            arguments: ProcessInfo.processInfo.arguments,
            environment: ProcessInfo.processInfo.environment,
            processIdentifier: ProcessInfo.processInfo.processIdentifier
        )
    }

    static func resolveActive(
        arguments: [String],
        environment: [String: String],
        processIdentifier: Int32
    ) -> Self? {
        if let configuration = parse(arguments: arguments) { return configuration }
        guard environment["XCTestConfigurationFilePath"] != nil else { return nil }
        return Self(
            identifier: "unit-host-\(processIdentifier)",
            shouldReset: true,
            seed: .none,
            failureFixture: nil,
            surface: .menu
        )
    }

    var databaseURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("PromptlyUITests", isDirectory: true)
            .appendingPathComponent(identifier, isDirectory: true)
            .appendingPathComponent("promptly.sqlite", isDirectory: false)
    }

    var defaultsSuiteName: String { "com.nabobery.Promptly.UITests.\(identifier)" }

    static func parse(arguments: [String]) -> Self? {
        guard arguments.contains("-ui-testing"),
              let rawIdentifier = value(after: "-ui-testing-id", in: arguments) else { return nil }
        let prefix = rawIdentifier
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.")).inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
            .prefix(24)
        let readablePrefix = prefix.isEmpty ? "run" : String(prefix)
        let identifier = "\(readablePrefix)-\(fnv1a(rawIdentifier))"
        let failure: FailureFixture?
        if arguments.contains("-ui-testing-failure") {
            guard let rawFailure = value(after: "-ui-testing-failure", in: arguments),
                  let fixture = FailureFixture(rawValue: rawFailure) else { return nil }
            failure = fixture
        } else {
            failure = nil
        }
        let surface: Surface
        if arguments.contains("-ui-testing-surface") {
            guard let rawSurface = value(after: "-ui-testing-surface", in: arguments),
                  let parsedSurface = Surface(rawValue: rawSurface) else { return nil }
            surface = parsedSurface
        } else {
            surface = .menu
        }
        return Self(
            identifier: identifier,
            shouldReset: arguments.contains("-ui-testing-reset"),
            seed: arguments.contains("-ui-testing-seed") ? .standard : .none,
            failureFixture: failure,
            surface: surface
        )
    }

    func prepareCleanState() throws {
        guard shouldReset else { return }
        let directory = databaseURL.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        UserDefaults(suiteName: defaultsSuiteName)?.removePersistentDomain(forName: defaultsSuiteName)
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private static func fnv1a(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }
}
#endif

#if UI_TEST_HOST
enum UITestHostAvailability {
    static let isIncluded = true
}
#endif
