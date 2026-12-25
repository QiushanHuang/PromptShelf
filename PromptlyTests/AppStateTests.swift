import AppKit
import XCTest
import GRDB
@testable import Promptly

@MainActor
final class AppStateTests: XCTestCase {
    private var db: DatabaseQueue?

    override func setUp() async throws {
        db = try TestDatabaseHelper.makeTestDatabase()
    }

    override func tearDown() async throws {
        db = nil
    }

    func test_init_configuresLauncherAndStartsHotkeys() throws {
        let launcher = LauncherCoordinatorMock()
        let hotkeys = HotkeyManagerMock()
        let center = NotificationCenter()

        let sut = AppState(
            dbWriter: try XCTUnwrap(db),
            launcher: launcher,
            hotkeys: hotkeys,
            notificationCenter: center
        )
        _ = sut

        XCTAssertEqual(launcher.configureCallCount, 1)
        XCTAssertEqual(hotkeys.startCallCount, 1)
    }

    func test_hotkeyCallback_togglesLauncher() throws {
        let launcher = LauncherCoordinatorMock()
        let hotkeys = HotkeyManagerMock()

        let sut = AppState(
            dbWriter: try XCTUnwrap(db),
            launcher: launcher,
            hotkeys: hotkeys,
            notificationCenter: NotificationCenter()
        )
        _ = sut

        hotkeys.onOpenLauncher?()

        XCTAssertEqual(launcher.toggleCallCount, 1)
    }

    func test_terminate_stopsHotkeysAndCleansUpLauncher() throws {
        let launcher = LauncherCoordinatorMock()
        let hotkeys = HotkeyManagerMock()
        let sut = AppState(
            dbWriter: try XCTUnwrap(db),
            launcher: launcher,
            hotkeys: hotkeys,
            notificationCenter: NotificationCenter()
        )

        sut.terminate()

        XCTAssertEqual(hotkeys.stopCallCount, 1)
        XCTAssertEqual(launcher.cleanupCallCount, 1)
    }

    func test_appWillTerminateNotification_triggersTerminate() async throws {
        let launcher = LauncherCoordinatorMock()
        let hotkeys = HotkeyManagerMock()
        let center = NotificationCenter()

        let sut = AppState(
            dbWriter: try XCTUnwrap(db),
            launcher: launcher,
            hotkeys: hotkeys,
            notificationCenter: center
        )
        _ = sut

        center.post(name: .appWillTerminate, object: nil)

        let success = await eventually {
            hotkeys.stopCallCount == 1 && launcher.cleanupCallCount == 1
        }
        XCTAssertTrue(success)
    }

    private func eventually(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
        for _ in 0..<1_000 {
            if condition() {
                return true
            }
            await Task.yield()
        }
        return false
    }
}

@MainActor
final class AppDelegateLifecycleTests: XCTestCase {
    #if UI_TEST_HOST
    func test_uiTestLaunchConfiguration_requiresUniqueIdentifierAndNormalizesItForPaths() throws {
        let configuration = try XCTUnwrap(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "Run / 42", "-ui-testing-reset", "-ui-testing-seed"
        ]))

        XCTAssertTrue(configuration.identifier.hasPrefix("Run-42-"))
        XCTAssertLessThanOrEqual(configuration.identifier.count, 41)
        XCTAssertTrue(configuration.shouldReset)
        XCTAssertEqual(configuration.seed, .standard)
        XCTAssertEqual(configuration.surface, .menu)
        XCTAssertTrue(configuration.databaseURL.path.contains(configuration.identifier))
        XCTAssertEqual(
            configuration.defaultsSuiteName,
            "com.nabobery.Promptly.UITests.\(configuration.identifier)"
        )
    }

    func test_uiTestLaunchConfiguration_hashPreventsSanitizationCollisionsAndBoundsLongValues() throws {
        let slash = try XCTUnwrap(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "run/a"
        ]))
        let question = try XCTUnwrap(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "run?a"
        ]))
        let long = try XCTUnwrap(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", String(repeating: "long-value-", count: 100)
        ]))

        XCTAssertNotEqual(slash.identifier, question.identifier)
        XCTAssertEqual(slash.identifier, UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "run/a"
        ])?.identifier)
        XCTAssertLessThanOrEqual(long.identifier.count, 41)
    }

    func test_uiTestLaunchConfiguration_rejectsMissingIdentifier() {
        XCTAssertNil(UITestLaunchConfiguration.parse(arguments: ["Promptly", "-ui-testing"]))
    }

    func test_uiTestLaunchConfiguration_supportsDeterministicFailureFixture() throws {
        let configuration = try XCTUnwrap(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "failure", "-ui-testing-failure", "search"
        ]))

        XCTAssertEqual(configuration.failureFixture, .search)
    }

    func test_uiTestLaunchConfiguration_parsesSurfaceAndRejectsUnknownSurface() throws {
        let configuration = try XCTUnwrap(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "settings",
            "-ui-testing-surface", "settingsData"
        ]))

        XCTAssertEqual(configuration.surface, .settingsData)
        XCTAssertNil(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "invalid",
            "-ui-testing-surface", "surprise"
        ]))
    }

    func test_uiTestLaunchConfiguration_rejectsUnknownOrMissingFailureFixtureValue() {
        XCTAssertNil(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "invalid", "-ui-testing-failure", "surprise"
        ]))
        XCTAssertNil(UITestLaunchConfiguration.parse(arguments: [
            "Promptly", "-ui-testing", "-ui-testing-id", "missing", "-ui-testing-failure"
        ]))
    }

    func test_uiTestLaunchConfiguration_resolvesExplicitUnitHostAndInactiveStates() throws {
        let explicit = try XCTUnwrap(UITestLaunchConfiguration.resolveActive(
            arguments: ["Promptly", "-ui-testing", "-ui-testing-id", "explicit"],
            environment: [:],
            processIdentifier: 7
        ))
        let unitHost = try XCTUnwrap(UITestLaunchConfiguration.resolveActive(
            arguments: ["Promptly"],
            environment: ["XCTestConfigurationFilePath": "/tmp/tests.xctestconfiguration"],
            processIdentifier: 42
        ))

        XCTAssertTrue(explicit.identifier.hasPrefix("explicit-"))
        XCTAssertEqual(unitHost.identifier, "unit-host-42")
        XCTAssertNil(UITestLaunchConfiguration.resolveActive(
            arguments: ["Promptly"],
            environment: [:],
            processIdentifier: 42
        ))
    }
    #endif

    func test_reopen_opensLauncherExactlyOnceAndReturnsFalse() {
        var reopenCount = 0
        let sut = AppDelegate(reopenHandler: { reopenCount += 1 })

        let handled = sut.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false)

        XCTAssertFalse(handled)
        XCTAssertEqual(reopenCount, 1)
    }

    func test_firstLaunchGuidePolicy_suppressesUITestingAndUnitTestHosts() {
        XCTAssertFalse(FirstLaunchGuidePolicy.shouldPresent(
            hasCompletedGuide: false,
            arguments: ["Promptly", "-ui-testing"],
            environment: [:]
        ))
        XCTAssertFalse(FirstLaunchGuidePolicy.shouldPresent(
            hasCompletedGuide: false,
            arguments: ["Promptly"],
            environment: ["XCTestConfigurationFilePath": "/tmp/test.xctestconfiguration"]
        ))
    }

    func test_firstLaunchGuidePolicy_onlyPresentsBeforeCompletion() {
        XCTAssertTrue(FirstLaunchGuidePolicy.shouldPresent(
            hasCompletedGuide: false,
            arguments: ["Promptly"],
            environment: [:]
        ))
        XCTAssertFalse(FirstLaunchGuidePolicy.shouldPresent(
            hasCompletedGuide: true,
            arguments: ["Promptly"],
            environment: [:]
        ))
    }

    func test_firstLaunchWindowClose_completesOnceAndReleasesReference() {
        var completionCount = 0
        var releaseCount = 0
        let sut = FirstLaunchGuideWindowDelegate(
            complete: { completionCount += 1 },
            releaseWindow: { releaseCount += 1 }
        )

        sut.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        sut.windowWillClose(Notification(name: NSWindow.willCloseNotification))

        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(releaseCount, 1)
    }

    func test_firstLaunchWindowClose_persistsCompletionSoGuideDoesNotReappear() throws {
        let suiteName = "FirstLaunchWindowClose-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(userDefaults: defaults)
        let sut = FirstLaunchGuideWindowDelegate(
            complete: settings.completeFirstLaunchGuide,
            releaseWindow: {}
        )

        sut.windowWillClose(Notification(name: NSWindow.willCloseNotification))

        let relaunchedSettings = AppSettings(userDefaults: defaults)
        XCTAssertFalse(FirstLaunchGuidePolicy.shouldPresent(
            hasCompletedGuide: relaunchedSettings.hasCompletedFirstLaunchGuide,
            arguments: ["Promptly"],
            environment: [:]
        ))
    }

    #if UI_TEST_HOST
    func test_uiTestingBuild_includesSpecialUITestHost() {
        XCTAssertTrue(UITestHostAvailability.isIncluded)
    }
    #endif
}

@MainActor
private final class LauncherCoordinatorMock: LauncherCoordinating {
    private(set) var configureCallCount = 0
    private(set) var toggleCallCount = 0
    private(set) var showCallCount = 0
    private(set) var hideCallCount = 0
    private(set) var cleanupCallCount = 0

    func toggle() {
        toggleCallCount += 1
    }

    func configure(searchEngine: SearchEngine, promptRepo: PromptRepository, settings: AppSettings) {
        _ = searchEngine
        _ = promptRepo
        _ = settings
        configureCallCount += 1
    }

    func show() {
        showCallCount += 1
    }

    func hide() {
        hideCallCount += 1
    }

    func cleanup() {
        cleanupCallCount += 1
    }
}

@MainActor
private final class HotkeyManagerMock: HotkeyManaging {
    var onOpenLauncher: (() -> Void)?

    private(set) var startCallCount = 0
    private(set) var stopCallCount = 0

    func start() {
        startCallCount += 1
    }

    func stop() {
        stopCallCount += 1
    }
}
