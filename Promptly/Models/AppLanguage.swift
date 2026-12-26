import Foundation
import KeyboardShortcuts
import Observation

/// Identifiers shared with the workbench. User-authored text is never a lookup key.
enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L10n.text("跟随系统", "System Default")
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        }
    }

    func resolved(preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard self == .system else { return self }
        for identifier in preferred {
            switch identifier.lowercased().prefix(while: { $0 != "-" && $0 != "_" }) {
            case "zh": return .simplifiedChinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    var locale: Locale {
        self == .system ? L10n.locale : Locale(identifier: rawValue)
    }
}

extension Notification.Name {
    static let promptShelfLanguageDidChange = Notification.Name("PromptShelf.LanguageDidChange")
}

struct LanguageSnapshot: Equatable, Codable, Sendable {
    let preference: AppLanguage
    let resolved: AppLanguage
    let revision: Int

    // The payload contains only fixed enum values and a monotonic revision.
    var script: String {
        let payload = """
        {"preference":"\(preference.rawValue)","resolved":"\(resolved.rawValue)","revision":\(revision)}
        """
        return """
        window.promptShelfLanguage = \(payload);
        document.documentElement?.setAttribute('lang', window.promptShelfLanguage.resolved);
        window.dispatchEvent(new CustomEvent('promptshelf-language', { detail: window.promptShelfLanguage }));
        """
    }
}

/// SwiftUI tracks reads. Errors can also be formatted on a database worker,
/// so both preference and resolved locale are read as one immutable value.
@Observable private final class LanguageStore: @unchecked Sendable {
    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var stored = LanguageSnapshot(
        preference: .system, resolved: AppLanguage.system.resolved(), revision: 0
    )

    var current: LanguageSnapshot {
        access(keyPath: \.current)
        return lock.withLock { stored }
    }

    @MainActor func set(_ next: LanguageSnapshot) {
        withMutation(keyPath: \.current) {
            lock.withLock { stored = next }
        }
    }
}

enum L10n {
    private static let store = LanguageStore()
    static var snapshot: LanguageSnapshot { store.current }
    static var isEnglish: Bool { snapshot.resolved == .english }
    static var locale: Locale { Locale(identifier: snapshot.resolved.rawValue) }

    static func text(_ chinese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
        isEnglish ? english() : chinese()
    }

    @MainActor static func apply(_ preference: AppLanguage, preferred: [String] = Locale.preferredLanguages) {
        let resolved = preference.resolved(preferred: preferred)
        let previous = snapshot
        KeyboardShortcuts.setLocalization(resolved.rawValue)
        guard preference != previous.preference || resolved != previous.resolved else { return }
        let next = LanguageSnapshot(preference: preference, resolved: resolved, revision: previous.revision + 1)
        store.set(next)
        NotificationCenter.default.post(name: .promptShelfLanguageDidChange, object: nil)
    }
}
