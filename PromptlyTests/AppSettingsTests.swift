import XCTest
@testable import Promptly

@MainActor
final class AppSettingsTests: XCTestCase {
    private var defaults: UserDefaults?
    private var suiteName: String?

    override func setUp() async throws {
        let suite = "AppSettingsTests-\(UUID().uuidString)"
        suiteName = suite
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        self.defaults = defaults
    }

    override func tearDown() async throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
    }

    private var sut: AppSettings {
        get throws {
            let defaults = try XCTUnwrap(defaults)
            return AppSettings(userDefaults: defaults)
        }
    }

    func test_defaults_areRegistered() throws {
        let sut = try self.sut

        XCTAssertEqual(sut.appearance, .system)
        XCTAssertFalse(sut.showInDock)
        XCTAssertEqual(sut.defaultFolderId, "")
        XCTAssertTrue(sut.dismissAfterCopy)
        XCTAssertFalse(sut.hasCompletedFirstLaunchGuide)
        XCTAssertNil(sut.lastBackupDate)
        XCTAssertNil(sut.optionalDefaultFolderId)
    }

    func test_motionDefaultsAndCustomValuesSurvivePresetComparisonAndRestart() throws {
        let initial = try sut
        XCTAssertEqual(initial.notchMotion.preset, .soft)
        XCTAssertEqual(initial.notchMotion.parameters, .soft)
        XCTAssertEqual(initial.notchMotion.hoverDelay, 180)
        initial.notchMotion.preset = .lively
        initial.notchMotion.tune(\.opening, value: 380)
        XCTAssertEqual(initial.notchMotion.preset, .custom)
        XCTAssertEqual(initial.notchMotion.parameters.closing, NotchMotionParameters.lively.closing)
        initial.notchMotion.tune(\.elasticity, value: 26)
        initial.notchMotion.tune(\.closing, value: 159)
        initial.notchMotion.changeDelay(112)
        initial.notchMotion.preset = .smooth
        initial.notchActivationMode = .click
        let restored = try sut
        XCTAssertEqual(restored.notchMotion.preset, .smooth)
        XCTAssertEqual(restored.notchMotion.parameters, .smooth)
        XCTAssertEqual(restored.notchMotion.hoverDelay, 112)
        restored.notchMotion.preset = .custom
        XCTAssertEqual(restored.notchMotion.parameters, .init(opening: 380, closing: 159, elasticity: 26))
        restored.notchMotion.preset = .off
        let disabled = try sut
        XCTAssertEqual(disabled.notchMotion.preset, .off)
        XCTAssertEqual(disabled.notchActivationMode, .click)
        XCTAssertTrue(disabled.notchEnabled)
        XCTAssertEqual(disabled.notchMotion.custom, restored.notchMotion.custom)
    }

    func test_invalidAnimationPreferencesUseSafeValues() {
        let settings = NotchMotionSettings(stored: [
            "preset": "unrecognized", "opening": -8, "closing": 90_000, "elasticity": 134, "delay": -20
        ])
        XCTAssertEqual(settings.preset, .soft)
        XCTAssertEqual(settings.custom, .init(opening: 200, closing: 360, elasticity: 100))
        XCTAssertEqual(settings.hoverDelay, 60)
        var next = NotchMotionSettings(stored: ["preset": "custom", "opening": "invalid"])
        XCTAssertEqual(next.parameters, .soft)
        next.changeDelay(Int.max)
        next.tune(\.opening, value: Int.max)
        next.tune(\.closing, value: Int.min)
        next.tune(\.elasticity, value: -1)
        XCTAssertEqual(next.hoverDelay, 600)
        XCTAssertEqual(next.parameters, .init(opening: 560, closing: 120, elasticity: 0))
    }

    func test_values_persistAcrossInstances() throws {
        let defaults = try XCTUnwrap(defaults)

        let first = AppSettings(userDefaults: defaults)
        first.appearance = .dark
        first.showInDock = true
        first.defaultFolderId = "folder-1"
        first.dismissAfterCopy = false
        first.hasCompletedFirstLaunchGuide = true

        let backupDate = Date(timeIntervalSince1970: 1_700_000_000)
        first.lastBackupDate = backupDate

        let second = AppSettings(userDefaults: defaults)
        XCTAssertEqual(second.appearance, .dark)
        XCTAssertTrue(second.showInDock)
        XCTAssertEqual(second.defaultFolderId, "folder-1")
        XCTAssertFalse(second.dismissAfterCopy)
        XCTAssertTrue(second.hasCompletedFirstLaunchGuide)
        XCTAssertEqual(second.lastBackupDate?.timeIntervalSince1970, backupDate.timeIntervalSince1970)
        XCTAssertEqual(second.optionalDefaultFolderId, "folder-1")
    }

    func test_dismissAfterCopy_whenKeyMissing_defaultsToTrue() throws {
        let defaults = try XCTUnwrap(defaults)
        defaults.removeObject(forKey: "dismissAfterCopy")

        let sut = AppSettings(userDefaults: defaults)
        XCTAssertTrue(sut.dismissAfterCopy)
    }

    func test_notchActivationMode_whenKeyMissing_registersHoverDefault() throws {
        let defaults = try XCTUnwrap(defaults)
        let settings = AppSettings(userDefaults: defaults)

        XCTAssertEqual(defaults.string(forKey: "notchActivationMode"), "hover")
        XCTAssertEqual(settings.notchActivationMode, .hover)
    }

    func test_notchActivationMode_persistsBothChoicesAcrossInstances() throws {
        let defaults = try XCTUnwrap(defaults)
        let settings = AppSettings(userDefaults: defaults)

        settings.notchActivationMode = .click
        XCTAssertEqual(AppSettings(userDefaults: defaults).notchActivationMode, .click)

        settings.notchActivationMode = .hover
        XCTAssertEqual(AppSettings(userDefaults: defaults).notchActivationMode, .hover)
    }

    func test_notchActivationMode_unknownValueFallsBackWithoutEnablingNotch() throws {
        let defaults = try XCTUnwrap(defaults)
        defaults.set("unsupported-mode", forKey: "notchActivationMode")
        defaults.set(false, forKey: "notchEnabled")

        let settings = AppSettings(userDefaults: defaults)

        XCTAssertEqual(settings.notchActivationMode, .hover)
        XCTAssertFalse(settings.notchEnabled)
    }

    func test_notchActivationMode_isPreservedWhileEntryIsDisabled() throws {
        let defaults = try XCTUnwrap(defaults)
        let settings = AppSettings(userDefaults: defaults)
        settings.notchActivationMode = .click
        settings.notchEnabled = false

        let restored = AppSettings(userDefaults: defaults)
        XCTAssertFalse(restored.notchEnabled)
        XCTAssertEqual(restored.notchActivationMode, .click)
        restored.notchEnabled = true
        XCTAssertEqual(AppSettings(userDefaults: defaults).notchActivationMode, .click)
    }

    func test_optionalDefaultFolderId_whenEmpty_returnsNil() throws {
        let sut = try self.sut
        sut.defaultFolderId = ""

        XCTAssertNil(sut.optionalDefaultFolderId)
    }

    func test_firstLaunchGuide_isPresentedOnlyUntilCompletion() throws {
        let sut = try self.sut

        XCTAssertTrue(sut.shouldPresentFirstLaunchGuide)
        sut.completeFirstLaunchGuide()

        XCTAssertFalse(sut.shouldPresentFirstLaunchGuide)
        XCTAssertTrue(try self.sut.hasCompletedFirstLaunchGuide)
    }

    func test_obsoletePreferences_areNotRegisteredOrPersisted() throws {
        let defaults = try XCTUnwrap(defaults)
        _ = AppSettings(userDefaults: defaults)

        XCTAssertNil(defaults.object(forKey: "launchAtLogin"))
        XCTAssertNil(defaults.object(forKey: "playSounds"))
    }

    func test_init_removesPersistedLegacyPreferencesAndPreservesUnrelatedValues() throws {
        let defaults = try XCTUnwrap(defaults)
        defaults.set(true, forKey: "showInDock")

        for legacyValue in [false, true] {
            defaults.set(legacyValue, forKey: "playSounds")
            defaults.set(legacyValue, forKey: "launchAtLogin")

            _ = AppSettings(userDefaults: defaults)

            XCTAssertNil(defaults.object(forKey: "playSounds"))
            XCTAssertNil(defaults.object(forKey: "launchAtLogin"))
            XCTAssertTrue(defaults.bool(forKey: "showInDock"))
        }
    }
}

@MainActor
final class LaunchAtLoginControllerTests: XCTestCase {
    func test_refresh_mapsEveryNativeStatus() {
        let service = LaunchAtLoginServiceMock()
        let sut = LaunchAtLoginController(service: service)

        for (native, expected) in [
            (LaunchAtLoginStatus.enabled, LaunchAtLoginStatus.enabled),
            (.notRegistered, .notRegistered),
            (.requiresApproval, .requiresApproval),
            (.unavailable, .unavailable)
        ] {
            service.status = native
            sut.refresh()
            XCTAssertEqual(sut.status, expected)
        }
    }

    func test_setEnabled_registerFailure_revertsToSystemTruthAndExposesError() async {
        let service = LaunchAtLoginServiceMock()
        service.status = .notRegistered
        service.registerError = TestError.expected
        let sut = LaunchAtLoginController(service: service)

        await sut.setEnabled(true)

        XCTAssertEqual(sut.status, .notRegistered)
        XCTAssertFalse(sut.isEnabled)
        XCTAssertNotNil(sut.error)
    }

    func test_setEnabled_unregisterFailure_revertsToSystemTruthAndExposesError() async {
        let service = LaunchAtLoginServiceMock()
        service.status = .enabled
        service.unregisterError = TestError.expected
        let sut = LaunchAtLoginController(service: service)

        await sut.setEnabled(false)

        XCTAssertEqual(sut.status, .enabled)
        XCTAssertTrue(sut.isEnabled)
        XCTAssertNotNil(sut.error)
    }

    func test_setEnabled_success_refreshesNativeStatus() async {
        let service = LaunchAtLoginServiceMock()
        let sut = LaunchAtLoginController(service: service)

        await sut.setEnabled(true)
        XCTAssertEqual(sut.status, .enabled)

        await sut.setEnabled(false)
        XCTAssertEqual(sut.status, .notRegistered)
    }

    func test_dismissError_clearsPresentedFailure() async {
        let service = LaunchAtLoginServiceMock()
        service.registerError = TestError.expected
        let sut = LaunchAtLoginController(service: service)

        await sut.setEnabled(true)
        XCTAssertNotNil(sut.error)

        sut.dismissError()
        XCTAssertNil(sut.error)
    }

    func test_setEnabled_whileOperationInFlight_ignoresConflictingIntent() async {
        let service = SuspendedLaunchAtLoginService()
        let sut = LaunchAtLoginController(service: service)

        let first = Task { await sut.setEnabled(true) }
        await service.waitUntilRegisterStarted()
        await sut.setEnabled(false)

        XCTAssertTrue(sut.isUpdating)
        XCTAssertEqual(service.unregisterCallCount, 0)

        service.finishRegister()
        await first.value
        XCTAssertFalse(sut.isUpdating)
        XCTAssertEqual(sut.status, .enabled)
    }
}

private enum TestError: Error { case expected }

@MainActor
private final class LaunchAtLoginServiceMock: LaunchAtLoginServicing {
    var status: LaunchAtLoginStatus = .notRegistered
    var registerError: Error?
    var unregisterError: Error?

    func register() async throws {
        if let registerError { throw registerError }
        status = .enabled
    }

    func unregister() async throws {
        if let unregisterError { throw unregisterError }
        status = .notRegistered
    }
}

@MainActor
private final class SuspendedLaunchAtLoginService: LaunchAtLoginServicing {
    var status: LaunchAtLoginStatus = .notRegistered
    private var registerContinuation: CheckedContinuation<Void, Never>?
    private var registerStartedContinuation: CheckedContinuation<Void, Never>?
    private(set) var unregisterCallCount = 0

    func register() async throws {
        registerStartedContinuation?.resume()
        registerStartedContinuation = nil
        await withCheckedContinuation { registerContinuation = $0 }
        status = .enabled
    }

    func unregister() async throws {
        unregisterCallCount += 1
        status = .notRegistered
    }

    func waitUntilRegisterStarted() async {
        guard registerContinuation == nil else { return }
        await withCheckedContinuation { registerStartedContinuation = $0 }
    }

    func finishRegister() {
        registerContinuation?.resume()
        registerContinuation = nil
    }
}
