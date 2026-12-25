import AppKit
import SwiftUI

enum SettingsPane: String {
    case general, shortcuts, data
}

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let promptRepo: PromptRepository
    let folderRepo: FolderRepository

    var body: some View {
        TabView(selection: $settings.currentSettingsPane) {
            GeneralSettingsView(settings: settings)
                .tabItem { Label("通用", systemImage: "gear") }
                .tag(SettingsPane.general)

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
        .frame(width: 520, height: 440)
        .background(ShelfBackdrop())
        .onAppear { syncAppearance(settings.appearance) }
        .onChange(of: settings.appearance) { _, newAppearance in
            syncAppearance(newAppearance)
        }
    }

    private func syncAppearance(_ appearance: AppSettings.Appearance) {
        appearance.apply()
    }
}
