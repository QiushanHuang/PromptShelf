import AppKit
import KeyboardShortcuts
import Observation
import XCTest
@testable import Promptly

@MainActor
final class AppLanguageTests: XCTestCase {
    func test_systemLanguageUsesPreferenceOrderWithEnglishFallback() {
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["fr-FR", "zh-Hant", "en"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh_CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["en-GB", "zh-Hans-CN"]), .english)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: ["ja"]), .english)
        XCTAssertEqual(AppLanguage.system.resolved(preferred: []), .english)
        XCTAssertEqual(AppLanguage.english.resolved(preferred: ["zh"]), .english)
        XCTAssertEqual(AppLanguage.simplifiedChinese.resolved(preferred: ["en"]), .simplifiedChinese)
    }

    func test_interfacePreferenceSurvivesRestartWithoutChangingAnythingElse() throws {
        let prior = L10n.snapshot
        let suite = "AppLanguageTests.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            store.removePersistentDomain(forName: suite)
            L10n.apply(prior.preference, preferred: [prior.resolved.rawValue])
        }
        store.set("invalid", forKey: "interfaceLanguage")
        let settings = AppSettings(userDefaults: store)
        XCTAssertEqual(settings.language, .system)
        settings.notchMotion.tune(\.opening, value: 320)
        settings.notchActivationMode = .click
        settings.defaultFolderId = "user-folder-id"
        let before = store.persistentDomain(forName: suite) ?? [:]
        settings.language = .simplifiedChinese
        XCTAssertEqual(L10n.text("正文", "Content"), "正文")
        XCTAssertEqual(AppSettings(userDefaults: store).language, .simplifiedChinese)
        let snapshot = L10n.snapshot
        let changed = expectation(description: "A live SwiftUI observation is invalidated")
        withObservationTracking {
            _ = L10n.text("正文", "Content")
        } onChange: { changed.fulfill() }
        settings.language = .english
        wait(for: [changed], timeout: 1)
        XCTAssertEqual(L10n.text("正文", "Content"), "Content")
        XCTAssertEqual(AppSettings(userDefaults: store).language, .english)
        XCTAssertGreaterThan(L10n.snapshot.revision, snapshot.revision)
        XCTAssertEqual(L10n.snapshot.resolved, .english)
        let after = store.persistentDomain(forName: suite) ?? [:]
        XCTAssertEqual(before.filter { $0.key != "interfaceLanguage" } as NSDictionary,
                       after.filter { $0.key != "interfaceLanguage" } as NSDictionary)
        XCTAssertNil(after["AppleLanguages"])
    }

    func test_resolvedLanguageAndShortcutRecorderUseTheSameBundle() throws {
        let before = L10n.snapshot
        defer { L10n.apply(before.preference, preferred: [before.resolved.rawValue]) }
        let shortcut = KeyboardShortcuts.Name("Test.Recorder.\(UUID().uuidString)")
        for (preference, prompt) in [(AppLanguage.english, "Record Shortcut"), (.simplifiedChinese, "设置快捷键")] {
            L10n.apply(preference)
            let view = KeyboardShortcuts.RecorderCocoa(for: shortcut)
            XCTAssertEqual(view.placeholderString, prompt)
            XCTAssertEqual(L10n.locale.language.languageCode, preference == .english ? "en" : "zh")
            let encoded = try JSONEncoder().encode(L10n.snapshot)
            let payload = try JSONDecoder().decode(LanguageSnapshot.self, from: encoded)
            XCTAssertEqual(payload.resolved, preference)
            XCTAssertEqual(payload.preference, preference)
        }
    }
}
