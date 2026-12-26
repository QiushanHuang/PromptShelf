import SwiftUI

/// A short, local rehearsal using the shelf's actual contour and timing.
struct NotchMotionPreview: View {
    let selection: NotchMotionSettings
    let replay: Int
    let reduced: Bool
    let hoverEnabled: Bool
    @State private var start: Date?

    private struct Playback: Equatable {
        let preset: NotchMotionPreset
        let parameters: NotchMotionParameters
        let replay: Int
        let reduced: Bool
        let delay: Int
    }

    var body: some View {
        let request = Playback(
            preset: selection.preset,
            parameters: selection.parameters,
            replay: replay,
            reduced: reduced,
            delay: hoverEnabled ? selection.hoverDelay : 140
        )
        let demo = NotchMotionDemo(
            parameters: request.parameters, animated: request.preset != .off, delay: request.delay
        )
        ZStack {
            MotionWallpaper()
            if let start, !reduced {
                TimelineView(.animation) { timeline in
                    demo.drawing(elapsed: timeline.date.timeIntervalSince(start))
                }
            } else {
                demo.drawing(elapsed: demo.duration)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .environment(\.colorScheme, .dark)
        .task(id: request) {
            start = nil
            guard !reduced else { return }
            do {
                // Coalesce slider changes. Nothing ticks when the preview is at rest.
                try await Task.sleep(for: .milliseconds(110))
                start = .now
                try await Task.sleep(for: .seconds(demo.duration))
                start = nil
            } catch { return }
        }
        .onDisappear { start = nil }
    }
}

struct NotchMotionDemo {
    private static let geometry = NotchShelfGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1_352, height: 878),
        safeTop: 28.5,
        left: CGRect(x: 0, y: 849.5, width: 593.5, height: 28.5),
        right: CGRect(x: 758.5, y: 849.5, width: 593.5, height: 28.5)
    )
    let parameters: NotchMotionParameters
    let animated: Bool
    let delay: Int
    private var closing: TimeInterval { animated ? Double(parameters.closing) / 1_000 : 0 }
    private var opening: TimeInterval { animated ? Double(parameters.opening) / 1_000 : 0 }
    private var hold: TimeInterval { Double(delay) / 1_000 }
    var duration: TimeInterval { closing + hold + opening }

    func sample(elapsed: TimeInterval) -> (profile: NotchMotionProfile, time: CGFloat) {
        let geometry = Self.geometry
        let expanding = elapsed >= closing
        let profile = NotchMotionProfile(
            geometry: geometry,
            opening: expanding,
            start: expanding ? geometry.closedFrame.size : geometry.expandedFrame.size,
            parameters: parameters
        )
        if !animated { return (profile, elapsed >= duration ? 1 : 0) }
        let phase = expanding ? (elapsed - closing - hold) / opening : elapsed / closing
        return (profile, max(0, min(1, phase)))
    }

    func drawing(elapsed: TimeInterval) -> some View {
        let (profile, time) = sample(elapsed: elapsed)
        return Canvas { context, size in
            let full = Self.geometry.expandedFrame.size
            let scale = (size.height - 14) / full.height
            context.translateBy(x: (size.width - full.width * scale) / 2, y: 0)
            context.scaleBy(x: scale, y: scale)
            let rim = Path(profile.path(at: time, flipped: true))
            context.drawLayer { glass in
                glass.addFilter(.shadow(color: .black.opacity(0.24), radius: 7, y: 5))
                glass.fill(rim, with: .linearGradient(
                    Gradient(colors: [.black, Color(red: 0.06, green: 0.10, blue: 0.17), .black.opacity(0.84)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 100, y: full.height)
                ))
            }
            context.clip(to: rim)
            let progress = profile.contentProgress(at: time)
            context.opacity = profile.opening ? progress : 1 - progress
            context.translateBy(x: 0, y: profile.opening ? -9 * (1 - progress) : -6 * progress)
            drawContent(in: &context)
        }
    }

    private func drawContent(in context: inout GraphicsContext) {
        func block(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
            let frame = CGRect(x: x, y: y, width: width, height: height)
            context.fill(Path(roundedRect: frame, cornerRadius: min(11, height / 2)), with: .color(color))
        }
        let mint = Color(red: 0.48, green: 0.93, blue: 0.84)
        block(30, 40, 342, 35, .white.opacity(0.12))
        context.draw(Image(systemName: "magnifyingglass"), in: CGRect(x: 42, y: 48, width: 18, height: 18))
        block(76, 54, 87, 7, .white.opacity(0.38))
        context.draw(Image(systemName: "xmark"), in: CGRect(x: 388, y: 50, width: 15, height: 15))
        block(30, 90, 82, 20, mint.opacity(0.83))
        block(124, 90, 91, 20, .white.opacity(0.15))
        block(227, 90, 54, 20, .white.opacity(0.15))
        block(28, 122, 384, 40, mint.opacity(0.14))
        for (row, width) in [173, 217, 130, 192].enumerated() {
            let y = CGFloat(142 + row * 42)
            block(42, y - 7, 14, 14, row == 0 ? mint : .white.opacity(0.32))
            block(72, y - 4, CGFloat(width), 8, .white.opacity(row == 0 ? 0.9 : 0.60))
            block(370, y - 4, 25, 8, .white.opacity(0.35))
        }
    }
}

/// Static scenery stays outside the animated layer.
private struct MotionWallpaper: View {
    var body: some View {
        Canvas { context, size in
            let width = size.width
            let height = size.height
            let fill = Path(CGRect(origin: .zero, size: size))
            context.fill(fill, with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.14, green: 0.27, blue: 0.57), Color(red: 0.54, green: 0.68, blue: 0.91),
                    Color(red: 0.65, green: 0.90, blue: 0.87)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: width, y: height / 2)
            ))
            for index in 0...2 {
                let offset = CGFloat(index) * height * 0.2
                var wave = Path()
                wave.move(to: CGPoint(x: 0, y: height * 0.32 + offset))
                wave.addCurve(
                    to: CGPoint(x: width, y: height * 0.02 + offset),
                    control1: CGPoint(x: width * 0.44, y: height * 1.18 + offset),
                    control2: CGPoint(x: width * 0.74, y: height * 0.15 + offset)
                )
                wave.addLine(to: CGPoint(x: width, y: height))
                wave.addLine(to: CGPoint(x: 0, y: height))
                wave.closeSubpath()
                context.fill(wave, with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.05, green: 0.12, blue: 0.38).opacity(0.64),
                        Color(red: 0.05, green: 0.53, blue: 0.59).opacity(0.57)
                    ]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: width, y: height)
                ))
            }
        }
    }
}
