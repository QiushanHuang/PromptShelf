import SwiftUI

struct NotchMotionSettingsView: View {
    @Bindable var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var replay = 0

    private var motion: NotchMotionSettings { settings.notchMotion }
    private var hoverEnabled: Bool { settings.notchEnabled && settings.notchActivationMode == .hover }

    var body: some View {
        VStack(spacing: 15) {
            NotchMotionPreview(
                selection: motion, replay: replay, reduced: reduceMotion, hoverEnabled: hoverEnabled
            )
            .frame(height: 138)
            .accessibilityHidden(true)

            Picker("动画风格", selection: $settings.notchMotion.preset) {
                ForEach(NotchMotionPreset.allCases, id: \.self) { preset in
                    Text(preset.title).tag(preset)
                        .accessibilityIdentifier("settings.motion.\(preset.rawValue)")
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("灵动岛动画风格")
            .accessibilityIdentifier("settings.motion.preset")

            VStack(spacing: 9) {
                Group {
                    parameter("展开时长", \.opening, range: NotchMotionParameters.openingRange, id: "opening")
                    parameter("收起时长", \.closing, range: NotchMotionParameters.closingRange, id: "closing")
                    parameter("回弹幅度", \.elasticity, range: NotchMotionParameters.elasticityRange, id: "elasticity")
                }
                .disabled(motion.preset == .off)

                Divider()
                control("悬停等待", value: motion.hoverDelay, range: NotchMotionSettings.delayRange, id: "hover") {
                    settings.notchMotion.changeDelay($0)
                }
                .disabled(!hoverEnabled)
                .help("开启悬停展开后，控制鼠标停留多久才展开。")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 10) {
                Button("恢复默认") {
                    settings.notchMotion.preset = .soft
                    settings.notchMotion.changeDelay(NotchMotionSettings.defaultDelay)
                }
                .disabled(motion.preset == .soft && motion.hoverDelay == NotchMotionSettings.defaultDelay)
                .help("使用柔弹和默认悬停时间，保留你的自定义动画。")
                .accessibilityIdentifier("settings.motion.reset")
                Spacer()
                if reduceMotion {
                    Label("系统已开启减弱动态效果", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Button { replay &+= 1 } label: {
                        Label("重播", systemImage: "arrow.clockwise")
                    }
                    .accessibilityLabel("重播灵动岛动画")
                    .accessibilityIdentifier("settings.motion.replay")
                    .help("预览收起和展开")
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func parameter(
        _ label: String,
        _ key: WritableKeyPath<NotchMotionParameters, Int>,
        range: ClosedRange<Int>,
        id: String
    ) -> some View {
        control(label, value: motion.parameters[keyPath: key], range: range, id: id, percent: key == \.elasticity) {
            settings.notchMotion.tune(key, value: $0)
        }
    }

    private func control(
        _ label: String,
        value: Int,
        range: ClosedRange<Int>,
        id: String,
        percent: Bool = false,
        update: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(label).frame(width: 64, alignment: .leading)
            Slider(
                value: Binding(get: { Double(value) }, set: { update(Int($0.rounded())) }),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .accessibilityIdentifier("settings.motion.\(id)")
            .accessibilityLabel(label)
            .accessibilityValue(percent ? "\(value)%" : "\(value) 毫秒")
            Text(percent ? "\(value)%" : "\(value) ms")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 65, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 23)
    }
}
