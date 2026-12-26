import AppKit
import DynamicNotchKit
import QuartzCore
import SwiftUI

/// Shapes are in the fixed, expanded window's coordinate system. Only the
/// aperture moves. The camera edge, font size and row positions stay fixed.
struct NotchMotionProfile {
    let geometry: NotchShelfGeometry
    let opening: Bool
    let start: CGSize
    var parameters: NotchMotionParameters = .smooth

    var end: CGSize { opening ? geometry.expandedFrame.size : geometry.closedFrame.size }

    var duration: CFTimeInterval {
        let travel = geometry.expandedFrame.height - geometry.closedFrame.height
        let span = max(1, abs(geometry.expandedFrame.width - geometry.closedFrame.width))
        let distance = max(abs(end.height - start.height) / travel, abs(end.width - start.width) / span)
        let seconds = Double(opening ? parameters.opening : parameters.closing) / 1_000
        return seconds * max(0.32, min(1, sqrt(distance)))
    }

    /// Normalized critically damped response. The shoulders lead on open.
    /// On close the bottom edge retreats first, then the shoulders follow.
    func size(at progress: CGFloat) -> CGSize {
        guard progress > 0 else { return start }
        guard progress < 1 else { return end }
        let x = opening ? reveal(progress, horizontal: true) : Self.ease(progress)
        let y = opening ? reveal(progress, horizontal: false) : Self.ease(pow(progress, 0.82))
        return CGSize(width: start.width + (end.width - start.width) * x,
                      height: start.height + (end.height - start.height) * y)
    }

    /// One soft compression inside the panel. The rim never moves outside
    /// the window or across the last row, even at the strongest setting.
    private func reveal(_ t: CGFloat, horizontal: Bool) -> CGFloat {
        let amount = CGFloat(parameters.elasticity) / 100
        let smooth = Self.response(t, rate: horizontal ? 8.8 : 6.4)
        guard amount > 0 else { return smooth }
        let crest: CGFloat = horizontal ? 0.55 : 0.61
        let contact = min(1, t / crest)
        // This time warp brings velocity to zero at the first contact.
        let landing = contact + pow(contact, 3) * (1 - contact)
        let approach = Self.response(landing, rate: horizontal ? 5.5 : 4.3)
        let wave = sin(.pi * max(0, (t - crest) / (1 - crest)))
        let recoil = (horizontal ? 0.028 : 0.034) * amount * wave * wave
        return smooth + (approach - smooth) * min(1, amount / 0.3) - recoil
    }

    private static func response(_ time: CGFloat, rate: CGFloat) -> CGFloat {
        let phase = time * rate
        return (1 - (1 + phase) * exp(-phase)) / (1 - (1 + rate) * exp(-rate))
    }

    private static func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }

    func path(at progress: CGFloat, flipped: Bool) -> CGPath {
        let size = size(at: progress)
        let full = geometry.expandedFrame
        let closed = geometry.closedFrame
        let amount = max(0, min(1, (size.height - closed.height) / (full.height - closed.height)))
        let center = closed.midX - full.minX + (full.midX - closed.midX) * amount
        let rect = CGRect(x: center - size.width / 2, y: 0, width: size.width, height: size.height)
        let shape = NotchShape(
            topCornerRadius: min(8, size.height * 0.27),
            bottomCornerRadius: min(27, size.height * 0.63)
        )
        let path = shape.path(in: rect).cgPath
        if flipped { return path }
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: full.height)
        return path.copy(using: &flip) ?? path
    }

    func contentProgress(at time: CGFloat) -> CGFloat {
        let blend = min(1, CGFloat(parameters.elasticity) / 30)
        let phase = opening ? (time - 0.09) / (0.63 - 0.15 * blend) : time / 0.65
        return Self.ease(min(1, max(0, phase)))
    }
}

/// Core Animation interpolates the sampled contour on the compositor. No
/// display link, idle timer, per-frame NSWindow resize or SwiftUI layout.
@MainActor
final class NotchShelfMotion {
    enum Direction { case opening, closing }
    private(set) var target: Direction?
    private var generation: UInt64 = 0
    private var aperture: CAShapeLayer?
    private weak var surface: CALayer?
    private weak var foreground: CALayer?
    private let count = 40

    var isClosing: Bool { target == .closing }

    func cancel() {
        generation &+= 1
        target = nil
        aperture?.removeAnimation(forKey: "shelf.aperture")
        if let aperture, surface?.mask === aperture { surface?.mask = nil }
        foreground?.removeAnimation(forKey: "shelf.text")
        foreground?.removeAnimation(forKey: "shelf.lift")
        aperture = nil
        surface = nil
        foreground = nil
    }

    func transition(
        surface: CALayer,
        foreground: CALayer,
        geometry: NotchShelfGeometry,
        parameters: NotchMotionParameters,
        opening: Bool,
        completion: @escaping @MainActor () -> Void
    ) {
        let direction: Direction = opening ? .opening : .closing
        guard target != direction else { return }
        let initial = opening ? geometry.closedFrame.size : geometry.expandedFrame.size
        let current = aperture?.presentation()?.path ?? aperture?.path
        let start = current?.boundingBoxOfPath.size ?? initial
        let profile = NotchMotionProfile(geometry: geometry, opening: opening, start: start, parameters: parameters)
        let initialAlpha: CGFloat = opening ? 0 : 1
        let alpha = target == nil ? initialAlpha : CGFloat(foreground.presentation()?.opacity ?? Float(initialAlpha))
        let offset = target == nil ? (opening ? CGFloat(9) : 0) : (foreground.presentation()?.transform.m42 ?? 0)
        let mask = CAShapeLayer()
        mask.frame = surface.bounds
        mask.contentsScale = surface.contentsScale
        mask.fillColor = NSColor.black.cgColor
        let times = (0...count).map { CGFloat($0) / CGFloat(count) }
        var paths = times.map { profile.path(at: $0, flipped: surface.isGeometryFlipped) }
        if let current { paths[0] = current }
        let blend = times.map { profile.contentProgress(at: $0) }
        let finalAlpha: CGFloat = opening ? 1 : 0
        let finalOffset: CGFloat = opening ? 0 : 6
        let shape = animation("path", paths, duration: profile.duration)
        let fade = animation("opacity", blend.map { alpha + (finalAlpha - alpha) * $0 }, duration: profile.duration)
        let translations = blend.map { offset + (finalOffset - offset) * $0 }
        let lift = animation("transform.translation.y", translations, duration: profile.duration)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cancel()
        let token = generation
        self.surface = surface
        self.foreground = foreground
        target = direction
        aperture = mask
        mask.path = paths.first
        surface.mask = mask
        shape.delegate = MotionCompletion { [weak self] in
            guard let self, self.generation == token else { return }
            // Do not expose an unmasked, full-size surface for one frame on close.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.cancel()
            completion()
            CATransaction.commit()
        }
        mask.add(shape, forKey: "shelf.aperture")
        foreground.add(fade, forKey: "shelf.text")
        foreground.add(lift, forKey: "shelf.lift")
        CATransaction.commit()
    }

    private func animation(_ key: String, _ values: [Any], duration: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.duration = duration
        animation.calculationMode = .linear
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        return animation
    }
}

private final class MotionCompletion: NSObject, CAAnimationDelegate {
    let finish: @MainActor @Sendable () -> Void

    init(_ finish: @escaping @MainActor @Sendable () -> Void) {
        self.finish = finish
    }

    func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        Task { @MainActor [finish] in finish() }
    }
}
