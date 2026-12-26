import Foundation

enum NotchMotionPreset: String, CaseIterable, Sendable {
    case quick, smooth, soft, lively, custom, off

    var title: String {
        switch self {
        case .quick: L10n.text("轻快", "Quick")
        case .smooth: L10n.text("顺滑", "Smooth")
        case .soft: L10n.text("柔弹", "Soft")
        case .lively: L10n.text("灵动", "Lively")
        case .custom: L10n.text("自定义", "Custom")
        case .off: L10n.text("无动画", "Off")
        }
    }
}

struct NotchMotionParameters: Equatable, Sendable {
    static let openingRange = 200...560
    static let closingRange = 120...360
    static let elasticityRange = 0...100
    static let quick = Self(opening: 240, closing: 150, elasticity: 0)
    static let smooth = Self(opening: 320, closing: 200, elasticity: 0)
    static let soft = Self(opening: 400, closing: 220, elasticity: 45)
    static let lively = Self(opening: 460, closing: 240, elasticity: 85)

    var opening: Int
    var closing: Int
    var elasticity: Int

    var bounded: Self {
        Self(
            opening: Self.openingRange.clamp(opening),
            closing: Self.closingRange.clamp(closing),
            elasticity: Self.elasticityRange.clamp(elasticity)
        )
    }
}

/// Keep the last personal curve when comparing presets. Pointer intent is
/// independent of the animation, including when animations are turned off.
struct NotchMotionSettings: Equatable, Sendable {
    static let delayRange = 60...600
    static let defaultDelay = 180
    var preset: NotchMotionPreset = .soft
    private(set) var custom: NotchMotionParameters = .soft
    private(set) var hoverDelay = Self.defaultDelay

    var parameters: NotchMotionParameters {
        switch preset {
        case .quick: .quick
        case .smooth: .smooth
        case .soft: .soft
        case .lively: .lively
        case .custom, .off: custom
        }
    }

    mutating func tune(_ field: WritableKeyPath<NotchMotionParameters, Int>, value: Int) {
        var next = parameters
        next[keyPath: field] = value
        custom = next.bounded
        preset = .custom
    }

    mutating func changeDelay(_ value: Int) { hoverDelay = Self.delayRange.clamp(value) }

    init(stored: [String: Any]? = nil) {
        guard let stored else { return }
        preset = NotchMotionPreset(rawValue: stored["preset"] as? String ?? "") ?? .soft
        custom = NotchMotionParameters(
            opening: stored["opening"] as? Int ?? custom.opening,
            closing: stored["closing"] as? Int ?? custom.closing,
            elasticity: stored["elasticity"] as? Int ?? custom.elasticity
        ).bounded
        changeDelay(stored["delay"] as? Int ?? Self.defaultDelay)
    }

    var stored: [String: Any] {
        [
            "preset": preset.rawValue, "opening": custom.opening, "closing": custom.closing,
            "elasticity": custom.elasticity, "delay": hoverDelay
        ]
    }
}

private extension ClosedRange where Bound == Int {
    func clamp(_ value: Int) -> Int { Swift.min(upperBound, Swift.max(lowerBound, value)) }
}
