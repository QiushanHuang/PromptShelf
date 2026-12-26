import AppKit
import Foundation
import Observation
import SwiftUI

enum NotchActivationMode: String, CaseIterable, Sendable {
    case hover
    case click
}

@Observable
@MainActor
final class AppSettings {
    enum Appearance: String, CaseIterable {
        case system
        case light
        case dark

        var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }

        var nsAppearance: NSAppearance? {
            switch self {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
        }

        /// Applies appearance globally and clears any per-window overrides so windows inherit from the app setting.
        @MainActor
        func apply() {
            let application = NSApplication.shared
            application.appearance = nsAppearance

            for window in application.windows where window.appearance != nil {
                window.appearance = nil
            }
        }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let appearance = "appearance"
        static let showInDock = "showInDock"
        static let defaultFolderId = "defaultFolderId"
        static let lastBackupDate = "lastBackupDate"
        static let dismissAfterCopy = "dismissAfterCopy"
        static let hasCompletedFirstLaunchGuide = "hasCompletedFirstLaunchGuide"
        static let notchActivationMode = "notchActivationMode"
        static let notchMotion = "notchMotion.v1"
        static let language = "interfaceLanguage"
    }

    // Window navigation only. Never persist a selected tab across launches.
    var currentSettingsPane: SettingsPane = .general

    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            defaults.set(language.rawValue, forKey: Keys.language)
            L10n.apply(language)
        }
    }

    var notchEnabled = true {
        didSet { defaults.set(notchEnabled, forKey: "notchEnabled") }
    }

    var notchActivationMode: NotchActivationMode = .hover {
        didSet { defaults.set(notchActivationMode.rawValue, forKey: Keys.notchActivationMode) }
    }

    var notchMotion = NotchMotionSettings() {
        didSet {
            if notchMotion != oldValue { defaults.set(notchMotion.stored, forKey: Keys.notchMotion) }
        }
    }

    var appearance: Appearance = .system {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    var showInDock = false {
        didSet { defaults.set(showInDock, forKey: Keys.showInDock) }
    }

    var defaultFolderId = "" {
        didSet { defaults.set(defaultFolderId, forKey: Keys.defaultFolderId) }
    }

    var dismissAfterCopy = true {
        didSet { defaults.set(dismissAfterCopy, forKey: Keys.dismissAfterCopy) }
    }

    var hasCompletedFirstLaunchGuide = false {
        didSet { defaults.set(hasCompletedFirstLaunchGuide, forKey: Keys.hasCompletedFirstLaunchGuide) }
    }

    var shouldPresentFirstLaunchGuide: Bool { !hasCompletedFirstLaunchGuide }

    func completeFirstLaunchGuide() {
        hasCompletedFirstLaunchGuide = true
    }

    var lastBackupDate: Date? {
        didSet { defaults.set(lastBackupDate?.timeIntervalSince1970 ?? 0, forKey: Keys.lastBackupDate) }
    }

    var optionalDefaultFolderId: String? {
        defaultFolderId.isEmpty ? nil : defaultFolderId
    }

    init(userDefaults: UserDefaults = .standard) {
        defaults = userDefaults
        language = AppLanguage(rawValue: userDefaults.string(forKey: Keys.language) ?? "") ?? .system

        // These legacy values were never authoritative. Remove them while preserving all current preferences.
        defaults.removeObject(forKey: "launchAtLogin")
        defaults.removeObject(forKey: "playSounds")

        // Register all default values for backward compatibility
        defaults.register(defaults: [
            Keys.appearance: Appearance.system.rawValue,
            Keys.showInDock: false,
            Keys.defaultFolderId: "",
            Keys.dismissAfterCopy: true,
            Keys.hasCompletedFirstLaunchGuide: false,
            Keys.notchActivationMode: NotchActivationMode.hover.rawValue
        ])

        notchEnabled = defaults.object(forKey: "notchEnabled") == nil ? true : defaults.bool(forKey: "notchEnabled")
        notchActivationMode = NotchActivationMode(rawValue: defaults.string(forKey: Keys.notchActivationMode) ?? "")
            ?? .hover
        notchMotion = NotchMotionSettings(stored: defaults.dictionary(forKey: Keys.notchMotion))
        appearance = Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        showInDock = defaults.bool(forKey: Keys.showInDock)
        defaultFolderId = defaults.string(forKey: Keys.defaultFolderId) ?? ""
        dismissAfterCopy = defaults.object(forKey: Keys.dismissAfterCopy) == nil
            ? true
            : defaults.bool(forKey: Keys.dismissAfterCopy)
        hasCompletedFirstLaunchGuide = defaults.bool(forKey: Keys.hasCompletedFirstLaunchGuide)

        let backupTimestamp = defaults.double(forKey: Keys.lastBackupDate)
        lastBackupDate = backupTimestamp > 0 ? Date(timeIntervalSince1970: backupTimestamp) : nil
    }
}

extension AppSettings.Appearance: RawRepresentable {}
