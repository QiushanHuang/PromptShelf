import XCTest
@testable import Promptly

@MainActor
final class PromptShelfFirstLaunchTests: XCTestCase {
    func test_firstLaunchOpensLibraryOnceWithoutWelcomeStep() throws {
        let suite = "PromptShelfFirstLaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(userDefaults: defaults)
        var openCount = 0
        FirstLaunchGuidePolicy.presentLibraryIfNeeded(settings: settings, environment: [:]) { openCount += 1 }
        FirstLaunchGuidePolicy.presentLibraryIfNeeded(settings: settings, environment: [:]) { openCount += 1 }
        XCTAssertEqual(openCount, 1)
        XCTAssertTrue(AppSettings(userDefaults: defaults).hasCompletedFirstLaunchGuide)
    }

    func test_testHostDoesNotOpenLibraryOrMarkOnboardingComplete() throws {
        let suite = "PromptShelfFirstLaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(userDefaults: defaults)
        FirstLaunchGuidePolicy.presentLibraryIfNeeded(
            settings: settings, environment: ["XCTestConfigurationFilePath": "test"]
        ) { XCTFail("Test startup must not show the library") }
        XCTAssertFalse(settings.hasCompletedFirstLaunchGuide)
    }
}
