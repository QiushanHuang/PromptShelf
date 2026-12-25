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
            Section("全局快捷键") {
                HStack(spacing: 12) {
                    Text("打开提示词面板")
                    Spacer(minLength: 8)
                    ShortcutRecorderControl(name: shortcutName, focusRequest: recorderFocusRequest) {
                        shortcutSettings.recorderDidChange($0)
                    }
                    .frame(width: 144, height: 28)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("settings.shortcutRecorder")
                    .accessibilityLabel("唤出面板快捷键")
                    Button("修改快捷键") { recorderFocusRequest += 1 }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("settings.modifyShortcut")
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("恢复默认") { shortcutSettings.restoreDefault() }
                        .disabled(shortcutSettings.isDefault)
                        .accessibilityIdentifier("settings.resetShortcut")
                        .help("恢复为 ⇧⌘P")
                    Button("清除") { shortcutSettings.clear() }
                        .disabled(shortcutSettings.shortcut == nil)
                        .accessibilityLabel("清除全局快捷键")
                        .accessibilityIdentifier("settings.clearShortcut")
                }
                if let message = shortcutSettings.errorMessage {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("settings.shortcutError")
                }
            }

            Section("辅助功能权限") {
                LabeledContent {
                    HStack(spacing: 8) {
                        Label(
                            accessibilityService.hasPermission ? "已允许" : "未允许",
                            systemImage: accessibilityService.hasPermission ? "checkmark.circle" : "lock"
                        )
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings.pastePermissionStatus")
                        Button("系统设置…") {
                            accessibilityService.openAccessibilitySettings()
                        }
                        .accessibilityLabel("打开辅助功能设置")
                        .accessibilityIdentifier("settings.openAccessibility")
                        Button {
                            accessibilityService.refreshPermission()
                        } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("刷新辅助功能授权状态")
                        .help("刷新授权状态")
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("自动粘贴")
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                            .help("Shift＋回车会粘贴到原应用，需要辅助功能权限。复制无需授权。")
                            .accessibilityLabel("自动粘贴需要辅助功能权限，复制无需授权")
                    }
                }
            }

            Section {
                DisclosureGroup("诊断", isExpanded: $diagnosticsExpanded) {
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

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(accessibilityService.appBundlePath)
                .font(.caption)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
                .help(accessibilityService.appBundlePath)
                .accessibilityLabel("当前应用位置")
                .accessibilityValue(accessibilityService.appBundlePath)
            HStack {
                Button(copiedDiagnostics ? "已复制" : "复制诊断信息") {
                    NSPasteboard.general.clearContents()
                    copiedDiagnostics = NSPasteboard.general.setString(diagnosticsString, forType: .string)
                    copyFailed = !copiedDiagnostics
                }
                Spacer()
                Button("重新启动") { accessibilityService.relaunchApp() }
                    .help("重新启动 PromptShelf，让系统重新识别授权状态。")
            }
            if copyFailed {
                Label("无法写入剪贴板，请重试。", systemImage: "exclamationmark.circle")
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
            "PromptShelf Accessibility Diagnostics",
            "bundleId=\(context.bundleIdentifier)",
            "appPath=\(context.appBundlePath)",
            "trusted=\(accessibilityService.hasPermission)",
            "debugger=\(context.debuggerDetected)",
            "xcodeEnv=\(context.xcodeEnvironmentDetected)",
            "signing=\(signingText)"
        ].joined(separator: "\n")
    }
}
