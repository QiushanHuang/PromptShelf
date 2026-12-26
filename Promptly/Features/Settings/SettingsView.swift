import AppKit
import SwiftUI

enum SettingsPane: String {
    case general, notch, shortcuts, data
}

struct SettingsView: View {
    static let size = CGSize(width: 520, height: 440)
    @Bindable var settings: AppSettings
    let promptRepo: PromptRepository
    let folderRepo: FolderRepository

    var body: some View {
        TabView(selection: $settings.currentSettingsPane) {
            GeneralSettingsView(settings: settings)
                .tabItem { Label(L10n.text("通用", "General"), systemImage: "gear") }
                .tag(SettingsPane.general)

            NotchMotionSettingsView(settings: settings)
                .tabItem { Label(L10n.text("灵动岛动画", "Notch Motion"), systemImage: "waveform.path") }
                .tag(SettingsPane.notch)

            HotkeySettingsView()
                .tabItem { Label(L10n.text("快捷键", "Shortcuts"), systemImage: "keyboard") }
                .tag(SettingsPane.shortcuts)

            DataSettingsView(
                promptRepo: promptRepo,
                folderRepo: folderRepo
            )
                .tabItem { Label(L10n.text("数据", "Data"), systemImage: "internaldrive") }
                .tag(SettingsPane.data)
        }
        .environment(\.locale, settings.language.locale)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(ShelfBackdrop())
        .onAppear { syncAppearance(settings.appearance) }
        .onChange(of: settings.appearance) { _, newAppearance in
            syncAppearance(newAppearance)
        }
    }

    private func syncAppearance(_ appearance: AppSettings.Appearance) {
        appearance.apply()
    }

    /// Give the tab strip its final width before AppKit lays out the first frame.
    static func makeWindow(state: AppState) -> NSWindow {
        let frame = NSRect(origin: .zero, size: size)
        let window = AppSettingsWindow(settingsFrame: frame)
        let settings = Self(
            settings: state.settings, promptRepo: state.promptRepo, folderRepo: state.folderRepo
        )
        .environmentObject(state)
        let host = NSHostingView(rootView: settings)
        host.sizingOptions = []
        host.frame = frame
        window.contentView = host
        window.center()
        return window
    }
}

/// The Workbench keeps this window even when its SwiftUI hierarchy is offscreen.
private final class AppSettingsWindow: NSWindow {
    init(settingsFrame frame: NSRect) {
        super.init(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        refreshLanguage()
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshLanguage(_:)), name: .promptShelfLanguageDidChange, object: nil
        )
    }

    @objc private func refreshLanguage(_ notification: Notification? = nil) {
        title = L10n.text("App 设置", "App Settings")
    }
}
