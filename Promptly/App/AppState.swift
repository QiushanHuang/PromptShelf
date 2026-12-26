import Foundation
import GRDB

extension Notification.Name {
    static let appWillTerminate = Notification.Name("appWillTerminate")
}

@MainActor
final class AppState: ObservableObject {
    let dbWriter: any DatabaseWriter
    let launcher: any LauncherCoordinating
    let settings: AppSettings
    let promptRepo: PromptRepository
    let folderRepo: FolderRepository
    let searchEngine: SearchEngine
    let clipboard = ClipboardManager.shared
    private(set) var notch: NotchCoordinator?
    let observer: DatabaseObserver
    lazy var workspace = WorkspaceWindow(state: self)

    private let hotkeys: any HotkeyManaging
    private let notificationCenter: NotificationCenter
    private var terminationObserver: NSObjectProtocol?
    private var localeObserver: NSObjectProtocol?

    init(
        dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter,
        settings: AppSettings? = nil,
        promptRepo: PromptRepository? = nil,
        folderRepo: FolderRepository? = nil,
        searchEngine: SearchEngine? = nil,
        observer: DatabaseObserver? = nil,
        launcher: (any LauncherCoordinating)? = nil,
        hotkeys: (any HotkeyManaging)? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.dbWriter = dbWriter
        self.settings = settings ?? AppSettings()
        self.promptRepo = promptRepo ?? PromptRepository(dbWriter: dbWriter)
        self.folderRepo = folderRepo ?? FolderRepository(dbWriter: dbWriter)
        self.searchEngine = searchEngine ?? SearchEngine(dbWriter: dbWriter)
        self.observer = observer ?? DatabaseObserver(dbWriter: dbWriter)
        self.launcher = launcher ?? LauncherCoordinator()
        self.hotkeys = hotkeys ?? HotkeyManager()
        self.notificationCenter = notificationCenter
        localeObserver = NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings.language == .system else { return }
                L10n.apply(.system)
            }
        }

        self.launcher.configure(
            searchEngine: self.searchEngine,
            promptRepo: self.promptRepo,
            settings: self.settings
        )

        self.hotkeys.onOpenLauncher = { [weak self] in
            self?.launcher.toggle()
        }
        self.hotkeys.start()
        #if !UI_TEST_HOST
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            let quickModel = LauncherViewModel(
                searchEngine: self.searchEngine, promptRepo: self.promptRepo, settings: self.settings
            )
            let presenter = NotchShelfPresenter(viewModel: quickModel, settings: self.settings)
            let notch = NotchCoordinator(onActivate: { [weak self] in
                let context = quickModel.lookupContext
                DispatchQueue.main.async { [weak self] in self?.launcher.show(context: context) }
            }, presenter: presenter)
            self.notch = notch
            notch.setEnabled(self.settings.notchEnabled)
            notch.start()
        }
        #endif

        terminationObserver = notificationCenter.addObserver(
            forName: .appWillTerminate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.terminate()
            }
        }
    }

    func terminate() {
        if let localeObserver {
            NotificationCenter.default.removeObserver(localeObserver)
            self.localeObserver = nil
        }
        notch?.stop()
        hotkeys.stop()
        launcher.cleanup()
        // Repositories and observers don't hold Tasks - ViewModels do
        // GRDB DatabaseQueue closes automatically when deallocated
    }
}
