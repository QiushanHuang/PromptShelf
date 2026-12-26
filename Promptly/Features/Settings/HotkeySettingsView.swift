import AppKit
import KeyboardShortcuts
import SwiftUI

struct HotkeySettingsView: View {
    @ObservedObject private var accessibilityService = AccessibilityService.shared
    @StateObject private var shortcutSettings: LauncherShortcutSettings
    @State private var recorderFocusRequest = 0
    private let shortcutName: KeyboardShortcuts.Name
    @State private var diagnosticsExpanded = false
    @State private var copiedDiagnostics = false
    @State private var copyFailed = false

    @MainActor
    init(shortcutName: KeyboardShortcuts.Name? = nil) {
        let name = shortcutName ?? LauncherShortcutSettings.editingName
        self.shortcutName = name
        _shortcutSettings = StateObject(wrappedValue: LauncherShortcutSettings(name: name))
    }

    var body: some View {
        Form {
            Section(L10n.text("全局快捷键", "Global Shortcut")) {
                HStack(spacing: 8) {
                    Text(L10n.text("打开快捷面板", "Open Quick Panel"))
                    Spacer(minLength: 8)
                    ShortcutRecorderControl(name: shortcutName, focusRequest: recorderFocusRequest) {
                        shortcutSettings.recorderDidChange($0)
                    }
                    .frame(width: 144, height: 28)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("settings.shortcutRecorder")
                    .accessibilityLabel(L10n.text("唤出面板快捷键", "Open Quick Panel shortcut"))
                    Button(L10n.text("修改快捷键", "Change Shortcut")) { recorderFocusRequest += 1 }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("settings.modifyShortcut")
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button(L10n.text("恢复默认", "Restore Default")) { shortcutSettings.restoreDefault() }
                        .disabled(shortcutSettings.isDefault)
                        .accessibilityIdentifier("settings.resetShortcut")
                        .help(L10n.text("恢复为 ⇧⌘P", "Restore ⇧⌘P"))
                    Button(L10n.text("清除", "Clear")) { shortcutSettings.clear() }
                        .disabled(shortcutSettings.shortcut == nil)
                        .accessibilityLabel(L10n.text("清除全局快捷键", "Clear global shortcut"))
                        .accessibilityIdentifier("settings.clearShortcut")
                }
                if let message = shortcutSettings.errorMessage {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("settings.shortcutError")
                }
            }

            Section(L10n.text("辅助功能权限", "Accessibility Access")) {
                LabeledContent {
                    HStack(spacing: 8) {
                        Label(
                            accessibilityService.hasPermission
                                ? L10n.text("已允许", "Allowed")
                                : L10n.text("未允许", "Not allowed"),
                            systemImage: accessibilityService.hasPermission ? "checkmark.circle" : "lock"
                        )
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings.pastePermissionStatus")
                        Button(L10n.text("系统设置…", "System Settings…")) {
                            accessibilityService.openAccessibilitySettings()
                        }
                        .accessibilityLabel(L10n.text("打开辅助功能设置", "Open Accessibility settings"))
                        .accessibilityIdentifier("settings.openAccessibility")
                        Button {
                            accessibilityService.refreshPermission()
                        } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(L10n.text("刷新辅助功能授权状态", "Refresh Accessibility permission status"))
                        .help(L10n.text("刷新授权状态", "Refresh permission status"))
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(L10n.text("自动粘贴", "Auto-paste"))
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                            .help(pasteHelp)
                            .accessibilityLabel(pasteHelp)
                    }
                }
            }

            Section {
                DisclosureGroup(L10n.text("诊断", "Diagnostics"), isExpanded: $diagnosticsExpanded) {
                    diagnostics
                }
                .accessibilityIdentifier("settings.diagnostics")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(8)
        .onAppear {
            accessibilityService.startMonitoring()
            shortcutSettings.refresh()
        }
        .onDisappear { accessibilityService.stopMonitoring() }
    }

    private var pasteHelp: String {
        L10n.text(
            "Shift＋回车会粘贴到原应用，需要辅助功能权限。复制无需授权。",
            "Shift-Return pastes into the previous app and requires Accessibility access. "
                + "Copying doesn’t require permission."
        )
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(accessibilityService.appBundlePath)
                .font(.caption)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
                .help(accessibilityService.appBundlePath)
                .accessibilityLabel(L10n.text("当前应用位置", "Current app location"))
                .accessibilityValue(accessibilityService.appBundlePath)
            HStack {
                Button(copiedDiagnostics ? L10n.text("已复制", "Copied") : L10n.text("复制诊断信息", "Copy Diagnostics")) {
                    NSPasteboard.general.clearContents()
                    copiedDiagnostics = NSPasteboard.general.setString(diagnosticsString, forType: .string)
                    copyFailed = !copiedDiagnostics
                }
                Spacer()
                Button(L10n.text("重新启动", "Relaunch")) { accessibilityService.relaunchApp() }
                    .help(L10n.text(
                        "重新启动 PromptShelf，让系统重新识别授权状态。",
                        "Relaunch PromptShelf so macOS can check its permissions again."
                    ))
            }
            if copyFailed {
                Label(
                    L10n.text("无法写入剪贴板，请重试。", "Couldn’t copy to the clipboard. Try again."),
                    systemImage: "exclamationmark.circle"
                )
                .foregroundStyle(.red)
                .font(.callout)
            }
        }
        .task(id: copiedDiagnostics) {
            guard copiedDiagnostics else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copiedDiagnostics = false }
        }
        .padding(.vertical, 8)
    }

    private var diagnosticsString: String {
        let context = accessibilityService.debugContext
        let signing = accessibilityService.codeSigningContext
        let signingText: String
        if let signing {
            signingText = "adhoc=\(signing.isAdHocSigned) "
                + "id=\(signing.signingIdentifier ?? "unknown") team=\(signing.teamIdentifier ?? "none")"
        } else {
            signingText = "unknown"
        }
        return [
            L10n.text("PromptShelf 辅助功能诊断", "PromptShelf Accessibility Diagnostics"),
            "bundleId=\(context.bundleIdentifier)",
            "appPath=\(context.appBundlePath)",
            "trusted=\(accessibilityService.hasPermission)",
            "debugger=\(context.debuggerDetected)",
            "xcodeEnv=\(context.xcodeEnvironmentDetected)",
            "signing=\(signingText)"
        ].joined(separator: "\n")
    }
}
