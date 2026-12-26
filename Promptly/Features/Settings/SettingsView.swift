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
                .tabItem { Label("通用", systemImage: "gear") }
                .tag(SettingsPane.general)

            NotchMotionSettingsView(settings: settings)
                .tabItem { Label("灵动岛动画", systemImage: "waveform.path") }
                .tag(SettingsPane.notch)

            HotkeySettingsView()
                .tabItem { Label("快捷键", systemImage: "keyboard") }
                .tag(SettingsPane.shortcuts)

            DataSettingsView(
                promptRepo: promptRepo,
                folderRepo: folderRepo
            )
            .tabItem { Label("数据", systemImage: "internaldrive") }
                .tag(SettingsPane.data)
        }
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
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        let settings = Self(
            settings: state.settings, promptRepo: state.promptRepo, folderRepo: state.folderRepo
        ).environmentObject(state)
        let host = NSHostingView(rootView: settings)
        host.sizingOptions = []
        host.frame = frame
        window.contentView = host
        window.isReleasedWhenClosed = false
        window.title = "App 设置"
        window.center()
        return window
    }
}
