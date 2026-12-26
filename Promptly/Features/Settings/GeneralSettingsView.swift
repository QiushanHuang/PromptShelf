import AppKit
import ServiceManagement
import SwiftUI

enum LaunchAtLoginStatus: Equatable {
    case enabled
    case notRegistered
    case requiresApproval
    case unavailable
}

@MainActor
protocol LaunchAtLoginServicing: AnyObject {
    var status: LaunchAtLoginStatus { get }
    func register() async throws
    func unregister() async throws
}

@MainActor
final class SystemLaunchAtLoginService: LaunchAtLoginServicing {
    var status: LaunchAtLoginStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .notRegistered: .notRegistered
        case .requiresApproval: .requiresApproval
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }

    func register() async throws { try SMAppService.mainApp.register() }
    func unregister() async throws { try await SMAppService.mainApp.unregister() }
}

@MainActor
@Observable
final class LaunchAtLoginController {
    private(set) var status: LaunchAtLoginStatus = .notRegistered
    private(set) var error: UserFacingError?
    private(set) var isUpdating = false
    private let service: any LaunchAtLoginServicing

    init(service: (any LaunchAtLoginServicing)? = nil) {
        self.service = service ?? SystemLaunchAtLoginService()
        refresh()
    }

    var isEnabled: Bool { status == .enabled }

    func refresh() {
        status = switch service.status {
        case .enabled: .enabled
        case .notRegistered: .notRegistered
        case .requiresApproval: .requiresApproval
        case .unavailable: .unavailable
        }
    }

    func setEnabled(_ enabled: Bool) async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        error = nil
        do {
            if enabled { try await service.register() } else { try await service.unregister() }
        } catch {
            self.error = .failed(.launchAtLogin)
        }
        refresh()
    }

    func dismissError() { error = nil }
}

struct GeneralSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Bindable var settings: AppSettings
    @State private var launchAtLogin = LaunchAtLoginController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(L10n.text("界面语言", "Language"), systemImage: "globe").accessibilityHidden(true)
                Spacer()
                Picker(L10n.text("界面语言", "Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityLabel(L10n.text("界面语言", "Language"))
                .accessibilityIdentifier("settings.language")
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)

            Form {
                quickAccess
                appearanceAndStartup
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 8)
        }
        .onAppear { launchAtLogin.refresh() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { launchAtLogin.refresh() }
        }
        .alert(item: Binding(
            get: { launchAtLogin.error },
            set: { if $0 == nil { launchAtLogin.dismissError() } }
        )) { error in
            Alert(
                title: Text(error.title),
                message: Text(error.message),
                primaryButton: .default(Text(L10n.text("打开登录项设置…", "Open Login Items…"))) {
                    openLoginItemsSettings()
                },
                secondaryButton: .cancel(Text(L10n.text("取消", "Cancel")))
            )
        }
    }

    private var quickAccess: some View {
        Section(L10n.text("快速取用", "Quick Access")) {
            Toggle(L10n.text("显示灵动岛入口", "Show Notch"), isOn: Binding(
                get: { settings.notchEnabled },
                set: { settings.notchEnabled = $0; appState.notch?.setEnabled($0) }
            ))
            .accessibilityIdentifier("settings.notchEnabled")

            Picker(L10n.text("展开方式", "Open on"), selection: $settings.notchActivationMode) {
                Text(L10n.text("悬停", "Hover")).tag(NotchActivationMode.hover)
                Text(L10n.text("点击", "Click")).tag(NotchActivationMode.click)
            }
            .pickerStyle(.segmented)
            .disabled(!settings.notchEnabled)
            .help(L10n.text(
                "悬停时可预览，点击后保持展开。选择“点击”可关闭悬停预览。",
                "Hover to preview. Click to keep the notch open. Choose Click to turn off hover previews."
            ))
            .accessibilityLabel(L10n.text("灵动岛展开方式", "How to open the notch"))
            .accessibilityIdentifier("settings.notchActivationMode")
            .onChange(of: settings.notchActivationMode) { appState.notch?.configurationChanged() }

            LabeledContent(L10n.text("灵动岛动画", "Notch Motion")) {
                Button {
                    settings.currentSettingsPane = .notch
                } label: {
                    HStack(spacing: 5) {
                        Text(settings.notchMotion.preset.title)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("settings.openNotchMotion")
                .accessibilityLabel(L10n.text("调整灵动岛动画", "Adjust notch motion"))
                .accessibilityValue(settings.notchMotion.preset.title)
            }

            Toggle(L10n.text("复制后收起面板", "Close panel after copying"), isOn: $settings.dismissAfterCopy)
                .accessibilityIdentifier("settings.dismissAfterCopy")
        }
    }

    private var appearanceAndStartup: some View {
        Section(L10n.text("外观与启动", "Appearance & Startup")) {
            Picker(L10n.text("外观", "Appearance"), selection: $settings.appearance) {
                ForEach(AppSettings.Appearance.allCases, id: \.self) { appearance in
                    Text(appearanceName(appearance))
                        .tag(appearance)
                        .accessibilityIdentifier("settings.appearance.\(appearance.rawValue)")
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("settings.appearancePicker")

            Toggle(L10n.text("在程序坞显示图标", "Show icon in Dock"), isOn: Binding(
                get: { settings.showInDock },
                set: { newValue in
                    settings.showInDock = newValue
                    NSApp.setActivationPolicy(newValue ? .regular : .accessory)
                }
            ))
            .accessibilityIdentifier("settings.showInDock")

            loginControl
        }
    }

    private func appearanceName(_ appearance: AppSettings.Appearance) -> String {
        switch appearance {
        case .system: L10n.text("跟随系统", "System")
        case .light: L10n.text("浅色", "Light")
        case .dark: L10n.text("深色", "Dark")
        }
    }

    private var loginHelp: String {
        if launchAtLogin.status == .unavailable {
            return L10n.text(
                "将 PromptShelf 放入“应用程序”后，可设置登录时启动。",
                "Move PromptShelf to Applications to enable Open at Login."
            )
        }
        return L10n.text("登录 macOS 时打开 PromptShelf。", "Open PromptShelf when you log in to macOS.")
    }

    @ViewBuilder private var loginControl: some View {
        Toggle(isOn: Binding(
            get: { launchAtLogin.isEnabled },
            set: { newValue in
                Task { await launchAtLogin.setEnabled(newValue) }
            }
        )) {
            HStack(spacing: 6) {
                Text(L10n.text("登录时启动", "Open at Login"))
                if launchAtLogin.status == .unavailable {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(loginHelp)
                } else if launchAtLogin.isUpdating {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(L10n.text("正在更新登录项", "Updating login item"))
                }
            }
        }
        .accessibilityIdentifier("settings.launchAtLogin")
        .disabled(launchAtLogin.status == .unavailable || launchAtLogin.isUpdating)
        .help(loginHelp)

        if launchAtLogin.status == .requiresApproval {
            LabeledContent(L10n.text("等待授权", "Approval needed")) {
                Button(L10n.text("打开登录项设置…", "Open Login Items…")) { openLoginItemsSettings() }
                    .help(L10n.text(
                        "在系统设置中允许 PromptShelf 登录时启动。",
                        "Allow PromptShelf to open at login in System Settings."
                    ))
            }
        }
    }

    private func openLoginItemsSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
