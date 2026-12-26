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
        Form {
            Section("快速取用") {
                Toggle("显示刘海入口", isOn: Binding(
                    get: { settings.notchEnabled },
                    set: { settings.notchEnabled = $0; appState.notch?.setEnabled($0) }
                ))
                .accessibilityIdentifier("settings.notchEnabled")

                Picker("展开方式", selection: $settings.notchActivationMode) {
                    Text("悬停").tag(NotchActivationMode.hover)
                    Text("点击").tag(NotchActivationMode.click)
                }
                .pickerStyle(.segmented)
                .disabled(!settings.notchEnabled)
                .help("悬停时可预览，点击后保持展开。选择“点击”可关闭悬停预览。")
                .accessibilityLabel("刘海展开")
                .accessibilityIdentifier("settings.notchActivationMode")
                .onChange(of: settings.notchActivationMode) { appState.notch?.configurationChanged() }

                LabeledContent("灵动岛动画") {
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
                    .accessibilityLabel("调整灵动岛动画")
                    .accessibilityValue(settings.notchMotion.preset.title)
                }

                Toggle("复制后收起面板", isOn: $settings.dismissAfterCopy)
                    .accessibilityIdentifier("settings.dismissAfterCopy")
            }

            Section("外观与启动") {
                Picker("外观", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases, id: \.self) { appearance in
                        Text(appearance == .system ? "跟随系统" : (appearance == .light ? "浅色" : "深色"))
                            .tag(appearance)
                            .accessibilityIdentifier("settings.appearance.\(appearance.rawValue)")
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings.appearancePicker")

                Toggle("在程序坞显示图标", isOn: Binding(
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
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(8)
        .onAppear { launchAtLogin.refresh() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { launchAtLogin.refresh() }
        }
        .alert(item: Binding(
            get: { launchAtLogin.error },
            set: { if $0 == nil { launchAtLogin.dismissError() } }
        )) { _ in
            Alert(
                title: Text("登录启动设置失败"),
                message: Text("请检查系统设置中的登录项权限。"),
                primaryButton: .default(Text("打开登录项设置…")) { openLoginItemsSettings() },
                secondaryButton: .cancel(Text("取消"))
            )
        }
    }

    @ViewBuilder private var loginControl: some View {
        Toggle(isOn: Binding(
            get: { launchAtLogin.isEnabled },
            set: { newValue in
                Task { await launchAtLogin.setEnabled(newValue) }
            }
        )) {
            HStack(spacing: 6) {
                Text("登录时启动")
                if launchAtLogin.status == .unavailable {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("移至“应用程序”后可开启登录启动")
                } else if launchAtLogin.isUpdating {
                    ProgressView().controlSize(.small).accessibilityLabel("正在更新登录项")
                }
            }
        }
        .accessibilityIdentifier("settings.launchAtLogin")
        .disabled(launchAtLogin.status == .unavailable || launchAtLogin.isUpdating)
        .help(launchAtLogin.status == .unavailable
              ? "将 PromptShelf 放入“应用程序”后，可设置登录时启动。" : "登录 macOS 时打开 PromptShelf。")

        if launchAtLogin.status == .requiresApproval {
            LabeledContent("等待授权") {
                Button("打开登录项设置…") { openLoginItemsSettings() }
                    .help("在系统设置中允许 PromptShelf 登录时启动。")
            }
        }
    }

    private func openLoginItemsSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
