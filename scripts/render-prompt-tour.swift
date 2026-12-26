// Render the illustrated README tour without opening the app or reading its library.
// Run scripts/render-prompt-tour.sh from a macOS checkout.
import AppKit
import ImageIO
import UniformTypeIdentifiers

private let width = 1440
private let height = 324
private let scale = 2
private let frameCount = 384
private let mint = 0x91EAC7
private let white = 0xF6FAF9
private let ink = 0x102C2A
private let muted = 0xB7CBCB
private typealias Point = CGPoint
private typealias Rect = CGRect
private typealias Path = NSBezierPath
private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
private func p(_ x: CGFloat, _ y: CGFloat) -> Point { Point(x: x, y: y) }
private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Rect {
    Rect(x: x, y: y, width: w, height: h)
}
private func range(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    max(0, min(1, (x - a) / (b - a)))
}
private func ease(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
    let t = range(x, a, b)
    return t * t * (3 - 2 * t)
}
private func between(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
    ease(t, a, b) * (1 - ease(t, c, d))
}
private func rounded(_ frame: Rect, _ radius: CGFloat) -> Path {
    Path(roundedRect: frame, xRadius: radius, yRadius: radius)
}
private func paint(_ path: Path, _ rgb: Int, _ alpha: CGFloat = 1) {
    color(rgb, alpha).setFill()
    path.fill()
}
private func plate(_ rect: Rect, _ radius: CGFloat, _ rgb: Int, _ alpha: CGFloat = 1) {
    paint(rounded(rect, radius), rgb, alpha)
}
private func dot(_ center: Point, _ r: CGFloat, _ rgb: Int, _ alpha: CGFloat = 1) {
    paint(Path(ovalIn: box(center.x - r, center.y - r, 2 * r, 2 * r)), rgb, alpha)
}
private func stroke(_ path: Path, _ rgb: Int, _ thickness: CGFloat, _ alpha: CGFloat = 1) {
    color(rgb, alpha).setStroke()
    path.lineWidth = thickness
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
}
private func line(_ points: [Point], _ rgb: Int, _ weight: CGFloat = 2, _ opacity: CGFloat = 1) {
    let path = Path()
    path.move(to: points[0])
    for v in points.dropFirst() { path.line(to: v) }
    stroke(path, rgb, weight, opacity)
}
private var ctx: CGContext { NSGraphicsContext.current!.cgContext }
private func group(_ opacity: CGFloat = 1, x: CGFloat = 0, y: CGFloat = 0, _ draw: () -> Void) {
    guard opacity > 0 else { return }
    let c = ctx
    c.saveGState()
    c.translateBy(x: x, y: y)
    if opacity < 1 {
        c.setAlpha(opacity)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
    }
    draw()
    if opacity < 1 { c.endTransparencyLayer() }
    c.restoreGState()
}
private func ramp(_ path: Path, _ from: Point, _ to: Point, _ colors: [Int]) {
    group {
        path.addClip()
        let stops = colors.map { color($0).cgColor } as CFArray
        ctx.drawLinearGradient(
            CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                colors: stops, locations: nil)!, start: from, end: to,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
}
private func shadow(_ path: Path, color base: Int = 0x02171B, _ alpha: CGFloat = 0.38) {
    group {
        ctx.setShadow(
            offset: CGSize(width: 0, height: 8 * scale), blur: CGFloat(15 * scale),
            color: color(0x01131A, alpha).cgColor)
        paint(path, base)
    }
}
@discardableResult
private func label(
    _ value: String, _ x: CGFloat, _ center: CGFloat, _ size: CGFloat,
    _ weight: NSFont.Weight = .medium, _ tint: Int = white, _ alignment: CGFloat = 0,
    track: CGFloat = 0, maxWidth: CGFloat = .infinity
) -> CGFloat {
    let text = value as NSString
    let chinese = value.unicodeScalars.contains { (0x3400...0x9fff).contains(Int($0.value)) }
    var font = NSFont.systemFont(ofSize: size, weight: weight)
    if chinese {
        let name =
            weight.rawValue >= NSFont.Weight.semibold.rawValue
            ? "Semibold" : (weight.rawValue >= NSFont.Weight.medium.rawValue ? "Medium" : "Regular")
        font = NSFont(name: "PingFangSC-" + name, size: size) ?? font
    }
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color(tint), .kern: track]
    let bounds = text.size(withAttributes: attrs)
    precondition(bounds.width <= maxWidth, "Text too wide \(bounds.width) > \(maxWidth) for \(value)")
    text.draw(at: p(x - bounds.width * alignment, center - bounds.height / 2), withAttributes: attrs)
    return bounds.width
}

// All background detail is anchored across the loop. No per-frame random noise.
private func landscape() {
    let screen = Path(rect: box(0, 0, CGFloat(width), CGFloat(height)))
    ramp(screen, p(100, 160), p(1420, 110), [0x0B1729, 0x102E3F, 0x16616F, 0x4EAAA8])
    var seed: UInt64 = 7392
    func noise() -> CGFloat {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat((seed >> 36) & 0xFFFF) / 65535
    }
    let light = p(1264, 73)
    for i in (1...18).reversed() { dot(light, CGFloat(33 + i * 10), 0xFBDBAD, 0.016) }
    dot(light, 34, 0xFFE2AB)
    for _ in 0..<135 {
        let x = noise() * 1440
        let y = noise() * 183
        if x > 30 && x < 392 && y > 30 { continue }
        if abs(x - light.x) < 52 && abs(y - light.y) < 53 { continue }
        dot(p(x, y), noise() * 1.15 + 0.45, white, 0.36 + noise() * 0.56)
    }
    for (x, y) in [(403, 57), (1055, 39), (1385, 94), (407, 225), (1137, 66)] {
        let a = CGFloat(x)
        let b = CGFloat(y)
        line([p(a - 3, b), p(a + 3, b)], 0xCCFAE9, 1.6, 0.87)
        line([p(a, b - 4), p(a, b + 4)], 0xCCFAE9, 1.6, 0.87)
    }
    for _ in 0..<28 {
        let x = 820 + noise() * 625
        let y = 68 + noise() * 116
        plate(box(x, y, noise() * 96 + 8, noise() * 1.6 + 0.6), 1, 0xFAE9CA, 0.16)
    }
    func ridge(_ heights: [CGFloat], _ tint: Int, _ jitter: CGFloat) {
        let path = Path()
        path.move(to: p(0, 340))
        let step = CGFloat(width) / CGFloat(heights.count - 1)
        for i in 0..<heights.count - 1 {
            for j in 0..<12 {
                let t = CGFloat(j) / 12
                let h = heights[i] + (heights[i + 1] - heights[i]) * t + (noise() - 0.5) * jitter
                path.line(to: p(step * (CGFloat(i) + t), h))
            }
        }
        path.line(to: p(1440, heights.last!))
        path.line(to: p(1440, 340))
        path.close()
        paint(path, tint)
    }
    ridge([310, 297, 302, 280, 227, 190, 151, 104, 152, 199, 167, 121, 141, 101, 129, 78, 87], 0x408E92, 6)
    ridge([320, 285, 312, 292, 258, 233, 156, 192, 213, 163, 135, 176, 182, 138, 177, 130, 97], 0x256A76, 5)
    ridge([288, 309, 324, 317, 284, 220, 237, 194, 245, 212, 171, 198, 237, 207, 234, 161, 150], 0x1A515F, 4)
    ramp(Path(rect: box(0, 234, 1440, 90)), p(0, 290), p(1440, 236), [0x102136, 0x185267, 0x4E9998])
    for _ in 0..<155 {
        let x = noise() * 1440
        let y = 235 + noise() * 83
        let lit = abs(x - light.x) < 36
        plate(
            box(x, y, noise() * 40 + 3, noise() * 1.6 + 0.45), 1, lit ? 0xFFE0AB : 0xB0DFDB, lit ? 0.58 : 0.19)
    }
    ridge([247, 253, 265, 251, 216, 202, 204, 256, 284, 272, 244, 248, 278, 307, 294, 257, 223], 0x123C4D, 2)
    ridge([225, 247, 258, 264, 262, 228, 256, 277, 293, 305, 310, 272, 269, 315, 342, 300, 260], 0x0F293B, 4)
    func pine(_ x: CGFloat, _ bottom: CGFloat, _ h: CGFloat) {
        let body = Path()
        body.move(to: p(x, bottom - h))
        for s in [CGFloat(-1), 1] {
            for i in 0..<8 {
                let j = s < 0 ? i : 7 - i
                let tier = CGFloat(j + 1)
                let tip = p(x + s * h * (0.03 + tier * 0.017), bottom - h * (0.82 - 0.092 * tier))
                let inner = p(x + s * h * tier * 0.005, tip.y - h * 0.055)
                body.line(to: s < 0 ? tip : inner)
                body.line(to: s < 0 ? inner : tip)
            }
            body.line(to: p(x, s < 0 ? bottom : bottom - h))
        }
        paint(body, 0x0A202F)
    }
    for _ in 0..<78 {
        let x = 1340 + 116 * noise()
        pine(x, 348 - (x - 1340) * 0.47, noise() * 65 + 23)
    }
    for _ in 0..<36 { pine(265 + noise() * 176, 340, 16 + noise() * 52) }
    let fog = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        colors: [
            color(0x0B192A, 0.92).cgColor, color(0x0B192A, 0.75).cgColor,
            color(0x0B192A, 0).cgColor,
        ] as CFArray, locations: nil)!
    ctx.drawLinearGradient(
        fog, start: p(37, 150), end: p(670, 150),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

private func lens(_ x: CGFloat, _ y: CGFloat, _ tint: Int) {
    stroke(Path(ovalIn: box(x - 9, y - 9, 14, 14)), tint, 2.3)
    line([p(x + 3, y + 3), p(x + 9, y + 9)], tint, 2.5)
}
private func copyGlyph(_ x: CGFloat, _ y: CGFloat, _ tint: Int) {
    stroke(rounded(box(x - 9, y - 10, 13, 15), 3), tint, 1.9)
    plate(box(x - 4, y - 5, 13, 15), 3, mint)
    stroke(rounded(box(x - 4, y - 5, 13, 15), 3), tint, 1.9)
}
private func check(_ x: CGFloat, _ y: CGFloat, _ tint: Int) {
    line([p(x - 8, y), p(x - 2, y + 6), p(x + 9, y - 6)], tint, 2.9)
}
private func pin(_ x: CGFloat, _ y: CGFloat, _ tint: Int) {
    group(x: x, y: y) {
        ctx.rotate(by: 0.69)
        line([p(-5, -8), p(5, -8)], tint, 2.6)
        plate(box(-3.8, -8, 7.6, 9), 2, tint)
        plate(box(-7, -1.5, 14, 4), 2, tint)
        line([p(0, 1), p(0, 9)], tint, 2.2)
    }
}
private func arrow(_ x: CGFloat, _ y: CGFloat, _ opacity: CGFloat = 1, press: CGFloat = 0) {
    group(opacity, x: x, y: y) {
        ctx.scaleBy(x: 1 - press * 0.16, y: 1 - press * 0.16)
        let path = Path()
        path.move(to: p(0, 0))
        for v in [p(1, 28), p(8.3, 21.8), p(14, 33.1), p(19.5, 30.5), p(14, 19.5), p(24, 18.6)] {
            path.line(to: v)
        }
        path.close()
        ctx.setShadow(offset: CGSize(width: 1, height: 2), blur: 5, color: color(0x091622, 0.52).cgColor)
        paint(path, 0x081620)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        stroke(path, white, 2.2)
    }
}

private struct Example: Decodable { let name, content: String }
private struct Library: Decodable { let prompts: [Example] }
private struct Tour {
    let logo: NSImage
    let prompts: [Example]
    let english: Bool
    private func tr(_ zh: String, _ en: String) -> String { english ? en : zh }

    func heading(_ t: CGFloat) {
        let words =
            english
            ? [
                ("Hover to read", "Preview the full prompt"),
                ("Search & copy", "Type U3, then press Return"),
                ("Edit in place", "Changes save as you type"),
                ("Tune motion", "Adjust speed and bounce"),
            ]
            : [
                ("悬停预览", "停在标题上查看全文"),
                ("搜索复制", "输入 U3，回车复制"),
                ("原地编辑", "边写边存，保留模板"),
                ("调整动效", "自定义速度与回弹"),
            ]
        let weights = [
            1 - ease(t, 78, 94) + ease(t, 357, 374), between(t, 78, 94, 175, 192),
            between(t, 175, 192, 267, 284), between(t, 267, 284, 357, 374),
        ]
        logo.draw(
            in: box(51, 43, 46, 46), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
            hints: nil)
        label("PromptShelf", 109, 66, 27, .semibold, 0xDCF6EF, track: -0.5)
        for i in words.indices {
            let enters = [357, 78, 175, 267][i]
            let arriving = t < CGFloat(enters + 18) && (i != 0 || t > 300)
            let w = weights[i]
            let reveal = max(0, 2 * w - 1)
            group(reveal, y: (arriving ? 1 : -1) * (1 - reveal) * 14) {
                label(words[i].0, 51, 142, 53, .bold, white, track: -1.6, maxWidth: 390)
                label(
                    words[i].1, 54, 204, english ? 25 : 28, .medium, 0xACEDDB, track: english ? -0.25 : 0.6,
                    maxWidth: 375)
            }
            let frame = box(55 + CGFloat(i) * 49, 260, 39, 6)
            plate(frame, 3, white, 0.22)
            plate(frame, 3, mint, w)
        }
    }

    func contour(_ w: CGFloat, _ h: CGFloat) -> Path {
        let path = Path()
        let upper: CGFloat = 10
        let lower = min(29, h * 0.60)
        let a = (w - 508) / 2
        let b = 508 + a
        let x = -a
        path.move(to: p(x, 0))
        path.curve(to: p(x + upper, upper), controlPoint1: p(x + 7, 0), controlPoint2: p(x + upper, 4))
        path.line(to: p(x + upper, h - lower))
        path.curve(
            to: p(x + upper + lower, h), controlPoint1: p(x + upper, h - 0.35 * lower),
            controlPoint2: p(x + upper + 0.35 * lower, h))
        path.line(to: p(b - upper - lower, h))
        path.curve(
            to: p(b - upper, h - lower), controlPoint1: p(b - upper - 0.35 * lower, h),
            controlPoint2: p(b - upper, h - 0.35 * lower))
        path.line(to: p(b - upper, upper))
        path.curve(to: p(b, 0), controlPoint1: p(b - upper, 4), controlPoint2: p(b - 7, 0))
        path.close()
        return path
    }

    func notch(_ t: CGFloat) {
        let folded = ease(t, 171, 182) - ease(t, 287, 303) + ease(t, 320, 331) - ease(t, 337, 358)
        var wide = 1 - folded
        var tall = wide
        // The final opening rests against the same rim as the first frame.
        for (a, b, bounce) in [(287, 303, 0.0), (337, 358, 0.045)] where t >= CGFloat(a) && t < CGFloat(b) {
            let u = range(t, CGFloat(a), CGFloat(b))
            func response(_ rate: CGFloat, _ crest: CGFloat, _ recoil: CGFloat) -> CGFloat {
                let s = min(1, u / crest)
                let v = rate * (s + pow(s, 3) * (1 - s))
                let wave = sin(.pi * range(u, crest, 1))
                return (1 - (1 + v) * exp(-v)) / (1 - (1 + rate) * exp(-rate)) - recoil * wave * wave
            }
            wide = response(5.5, 0.56, bounce * 0.68)
            tall = response(4.3, 0.61, bounce)
        }
        let typed = between(t, 105, 118, 177, 182)
        let h = 30 + tall * (275 - typed * 110)
        let path = contour(190 + wide * 318, h)
        group(1 - between(t, 178, 184, 279, 285), x: 450) {
            shadow(path)
            path.addClip()
            ramp(path, p(0, 0), p(0, 305), [0x020809, 0x102529, 0x173439])
            ramp(Path(rect: box(0, 0, 508, 32)), p(0, 0), p(0, 32), [0x000304, 0x020809])
            dot(p(254, 14), 4.5, 0x0C171E)
            dot(p(255, 13), 1.6, 0x233A45)
            let alpha = ease(tall, 0.27, 0.75)
            group(alpha, y: -9 * (1 - alpha)) {
                controls(t)
                let slide = between(t, 37, 50, 190, 198)
                group {
                    Path(rect: box(24, 130, 460, 164)).addClip()
                    for i in 0..<5 {
                        let top = 133 + CGFloat(i) * 40 - slide * 40
                        row(
                            i, top, selected: i == 1 ? 1 - slide : (i == 2 ? slide : 0),
                            slot: i, alpha: 1 - between(t, 104, 110, 179, 183))
                    }
                    row(4, 133 + 19 * (1 - typed), selected: 1, slot: 0, alpha: between(t, 110, 118, 177, 182))
                }
            }
            stroke(path, 0xABCAC8, 1.6, 0.31)
        }
    }

    func controls(_ t: CGFloat) {
        let focus = between(t, 91, 98, 165, 175)
        let done = between(t, 143, 149, 171, 179)
        plate(box(29, 36, 311, 42), 12, white, 0.1)
        stroke(rounded(box(29, 36, 311, 42), 12), mint, 2.1, focus)
        lens(51, 57, muted)
        let query = (t >= 103 && t < 182) ? (t < 110 ? "U" : "U3") : ""
        label(
            query.isEmpty ? tr("搜索提示词", "Search prompts") : query, 73, 57, 21, .medium,
            query.isEmpty ? muted : white)
        if focus > 0.5 && (t < 114 || (t < 139 && t > 126)) {
            plate(box(query.isEmpty ? 71 : (query == "U" ? 89 : 103), 45, 2, 24), 1, mint)
        }
        for i in 0..<2 {
            stroke(rounded(box(358, 46 + CGFloat(i) * 13, 23, 8), 2.2), muted, 2)
        }
        stroke(rounded(box(404, 46, 23, 22), 3), muted, 2)
        line([p(413, 47), p(413, 67)], muted, 2)
        line([p(456, 48), p(474, 66)], muted, 2.3)
        line([p(474, 48), p(456, 66)], muted, 2.3)
        plate(box(29, 88, 280, 36), 10, white, 0.065)
        plate(box(32, 91, 106, 30), 8, white, 0.17)
        label(tr("常用指令", "Common"), 85, 106, 20, .semibold, white, 0.5)
        label(tr("项目工作流", "Workflows"), 197, 106, 19, .medium, muted, 0.5)
        label(tr("全库", "All"), 281, 106, 19, .medium, muted, 0.5)
        pin(333, 106, muted)
        stroke(Path(ovalIn: box(352, 96, 20, 20)), muted, 2)
        line([p(362, 100), p(362, 106), p(367, 109)], muted, 2)
        plate(box(389, 88, 91, 36), 10, mint)
        group(max(0, 1 - 2 * done)) {
            copyGlyph(410, 106, ink)
            label(tr("复制", "Copy"), english ? 426 : 430, 106, english ? 18.5 : 20, .semibold, ink)
        }
        group(max(0, 2 * done - 1)) {
            check(406, 106, ink)
            label(tr("已复制", "Copied"), 418, 106, english ? 16.5 : 18, .semibold, ink)
        }
    }

    func row(_ index: Int, _ top: CGFloat, selected: CGFloat, slot: Int, alpha: CGFloat) {
        group(alpha, y: top) {
            plate(box(28, 0, 452, 36), 9, mint, 0.15 * selected)
            plate(box(29, 5, 3, 26), 1.5, mint, selected)
            if index < 4 { pin(51, 18, mint) }
            label(
                prompts[index].name, index < 4 ? 71 : 43, 18, english ? 18.5 : 21, .medium, white, maxWidth: 324
            )
            if index == 4 { label("U3  EN", 383, 18, 16, .semibold, mint, 0.5) }
            label("⌘\(slot+1)", 462, 18, 18, .medium, muted, 1)
        }
    }

    func preview(_ index: Int, _ a: CGFloat) {
        let content: [String]
        switch (english, index) {
        case (false, 1): content = ["回到问题本身，梳理事实、假设和约束。", "指出哪些前提值得验证，给出成本最低", "且能改变判断的检查。"]
        case (false, 2): content = ["对照最初目标，列出已经完成的工作", "和仍缺的证据。优先推荐一个能区分", "不同解释的下一步。"]
        case (true, 1):
            content = [
                "List the facts, assumptions and", "constraints. Which assumption could",
                "change the decision? Propose the", "least expensive way to test it.",
            ]
        case (true, 2):
            content = [
                "Compare the work so far with the", "original goal. What is done? What",
                "evidence is missing? Recommend one", "step that can distinguish between the",
                "remaining explanations.",
            ]
        default: preconditionFailure("No preview")
        }
        precondition(content.joined(separator: english ? " " : "") == prompts[index].content)
        group(a, x: 975 + 14 * (1 - a), y: english ? 109 : 118) {
            let path = rounded(box(0, 0, 412, english ? 78 + CGFloat(content.count) * 24 : 167), 23)
            shadow(path)
            ramp(path, p(0, 0), p(412, 167), [0x122E33, 0x133639])
            stroke(path, 0xD2FBF4, 1.2, 0.35)
            label(prompts[index].name, 23, 32, english ? 20 : 22, .semibold, white, maxWidth: 373)
            line([p(24, 56), p(388, 56)], white, 1, 0.19)
            for (i, text) in content.enumerated() {
                label(
                    text, 23, 77 + CGFloat(i) * (english ? 24 : 30), english ? 19 : 20.5, .regular, 0xE0F2EF,
                    maxWidth: 371)
            }
        }
    }

    func keyboard(_ t: CGFloat) {
        let alpha = between(t, 87, 97, 166, 176)
        group(alpha, x: 1005, y: 147 + 12 * (1 - alpha)) {
            for (i, item) in ["U", "3", "↵"].enumerated() {
                let u = CGFloat([103, 110, 143][i])
                let depth = between(t, u - 3, u, u + 3, u + 7)
                let frame = box(CGFloat(i) * 108, 0, i == 2 ? 131 : 94, 82)
                let base = rounded(frame.offsetBy(dx: 0, dy: 7), 18)
                shadow(base)
                paint(base, 0x102834)
                let key = rounded(frame.offsetBy(dx: 0, dy: 6 * depth), 18)
                ramp(key, p(0, 0), p(0, 84), [0xF5F9F8, 0xD4E6E3])
                paint(key, mint, depth)
                stroke(key, white, 1.5, 0.7)
                label(item, frame.midX, frame.midY + 6 * depth, 42, .semibold, ink, 0.5)
            }
        }
    }

    func editor(_ t: CGFloat) {
        let width = between(t, 177, 190, 268, 282)
        let height = between(t, 179, 194, 264, 280)
        group(between(t, 178, 182, 277, 282), x: 455, y: 27) {
            // Unfold from the top edge. Text stays on its final pixel grid.
            let window = rounded(box(256 * (1 - width), 0, 180 + 748 * width, 16 + 254 * height), 22)
            shadow(window)
            window.addClip()
            paint(window, 0xF6F9F8)
            plate(box(0, 0, 214, 270), 0, 0xE9EFEC)
            line([p(214, 0), p(214, 270)], 0xCFDCD5, 1.4)
            for (i, tint) in [0xF57366, 0xF5C150, 0x5BC890].enumerated() {
                dot(p(28 + CGFloat(i) * 22, 29), 6.9, tint)
            }
            plate(box(13, 60, 188, 39), 10, 0xD0E6DB)
            for i in 0..<5 {
                let y = CGFloat(79 + 40 * i)
                let tint = i == 0 ? 0x175F4C : 0x45615C
                if i == 1 {
                    pin(35, y, tint)
                } else if i == 0 {
                    for j in 0..<4 {
                        stroke(
                            rounded(box(CGFloat(26 + j % 2 * 11), y - 9 + CGFloat(j / 2 * 11), 7, 7), 1.6),
                            tint, 1.8)
                    }
                } else {
                    let folder = Path()
                    folder.move(to: p(26, y - 7))
                    for pt in [
                        p(33, y - 7), p(36, y - 4), p(45, y - 4), p(45, y + 7), p(26, y + 7), p(26, y - 7),
                    ] {
                        folder.line(to: pt)
                    }
                    stroke(folder, tint, 2)
                }
                label(
                    [
                        tr("全部提示词", "All Prompts"), tr("置顶", "Pinned"), tr("常用指令", "Common Commands"),
                        tr("项目工作流", "Project Workflows"), tr("资料库", "References"),
                    ][i], 55, y, english ? 15.5 : 20, .medium, tint, maxWidth: 153)
            }
            label(tr("全部提示词", "All Prompts"), 244, 34, 25, .semibold, ink)
            let saved = ease(t, 236, 243)
            group(saved) {
                check(423, 34, 0x217053)
                label(tr("已保存", "Saved"), 439, 34, 17, .medium, 0x217053)
            }
            plate(box(742, 16, 159, 36), 10, 0xE6EDEB)
            plate(box(823, 19, 75, 30), 8, 0xFFFFFF)
            label(tr("分栏", "Split"), 783, 34, 18, .medium, 0x667E77, 0.5)
            label(tr("浏览", "Browse"), 859, 34, 18, .semibold, ink, 0.5)
            let card = rounded(box(238, 65, 666, 182), 15)
            paint(card, 0xFFFFFF)
            stroke(card, 0x8CB8A8, 1.5)
            label(prompts[4].name, 260, 98, 23, .semibold, ink, maxWidth: 370)
            label("U3", english ? 478 : 550, 98, 18, .semibold, 0x478271)
            label("{ }", 757, 98, 22, .medium, 0x507E70, 0.5)
            plate(box(792, 81, 92, 33), 9, 0x205E4F)
            label(tr("复制", "Copy"), 838, 97, 19, .semibold, 0xFFFFFF, 0.5)
            let lines = [
                "Rewrite the following prompt around the intended outcome.",
                "Keep the constraints and return only the revised prompt.",
            ]
            let token = "{{Prompt}}"
            precondition(lines.joined(separator: " ") + "\n\n" + token == prompts[4].content)
            for (i, text) in lines.enumerated() {
                label(text, 260, 142 + CGFloat(i) * 29, 21, .regular, 0x263B39, maxWidth: 625)
            }
            let count = Int(range(t, 202, 233) * CGFloat(token.count))
            let typed = String(token.prefix(count))
            let size = label(typed, 260, 214, 22, .semibold, 0x16694F)
            if t < 241 && (count > 0 || t > 194) { plate(box(261 + size, 201, 2, 26), 1, 0x178161) }
            stroke(window, 0xFFFFFF, 2, 0.65)
        }
    }

    func motion(_ t: CGFloat) {
        let alpha = between(t, 275, 288, 352, 363)
        let change = ease(t, 310, 321)
        group(alpha, x: 973 + 12 * (1 - alpha), y: 103) {
            let pane = rounded(box(0, 0, 419, 194), 22)
            shadow(pane)
            ramp(pane, p(0, 0), p(419, 194), [0x112A34, 0x18393E])
            stroke(pane, white, 1.2, 0.28)
            label(tr("灵动岛动画", "Notch Motion"), 23, 31, 23, .semibold)
            plate(box(22, 56, 375, 37), 10, white, 0.105)
            plate(box(117 + change * 93, 59, 91, 31), 8, mint)
            for (index, choice) in [
                tr("轻快", "Quick"), tr("顺滑", "Smooth"), tr("柔弹", "Soft"), tr("灵动", "Lively"),
            ].enumerated() {
                let active = index == (change < 0.5 ? 1 : 2)
                label(choice, 70 + CGFloat(index) * 93, 74, 20, .semibold, active ? ink : white, 0.5)
            }
            for i in 0...1 {
                let y = CGFloat(124 + 39 * i)
                label(i == 0 ? tr("展开时长", "Opening") : tr("回弹幅度", "Bounce"), 23, y, 18.5, .medium, 0xD3E4DF)
                let fraction = i == 0 ? (1.0 / 3 + change * 2 / 9) : change * 0.45
                let distance: CGFloat = 174 * fraction
                plate(box(128, y - 3, 174, 6), 3, white, 0.2)
                plate(box(128, y - 3, distance, 6), 3, mint)
                dot(p(128 + distance, y), 8.5, white)
                let text = i == 0 ? "\(320+Int((80*change).rounded())) ms" : "\(Int((45*change).rounded()))%"
                label(text, 396, y, 18.5, .medium, 0xDAEEE7, 1)
            }
            let point = ease(t, 291, 310)
            arrow(
                169 + point * 99, 87 + 11 * (1 - point), between(t, 283, 292, 329, 340),
                press: between(t, 308, 312, 315, 320))
        }
    }

    func draw(_ t: CGFloat) {
        heading(t)
        notch(t)
        preview(1, 1 - ease(t, 29, 38) + ease(t, 363, 376))
        preview(2, between(t, 48, 57, 75, 84))
        let cursor = 1 - ease(t, 101, 109) + ease(t, 352, 367)
        let toward = between(t, 73, 94, 176, 186)
        let y = 192 - 135 * toward - sin(.pi * toward) * 35
        arrow(803 - 217 * toward, y, cursor, press: between(t, 92, 95, 98, 101))
        keyboard(t)
        editor(t)
        motion(t)
    }
}

private let artRect = box(0, 0, CGFloat(width), CGFloat(height))
private func bitmap(_ multiplier: Int, draw: () -> Void) -> CGImage {
    let gc = CGContext(
        data: nil, width: width * multiplier, height: height * multiplier, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    gc.scaleBy(x: CGFloat(multiplier), y: CGFloat(multiplier))
    gc.translateBy(x: 0, y: CGFloat(height))
    gc.scaleBy(x: 1, y: -1)
    gc.interpolationQuality = .high
    gc.setShouldSmoothFonts(false)
    gc.setAllowsFontSmoothing(false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: gc, flipped: true)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return gc.makeImage()!
}
private func image(_ frame: CGImage) {
    group {
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(frame, in: artRect)
    }
}
@main
private enum Render {
    static func main() throws {
        let args = CommandLine.arguments
        precondition(args.count > 2 && ["en", "zh"].contains(args[2]), "Usage: draw OUTPUT en|zh [FRAME ...]")
        let english = args[2] == "en"
        let root = URL(fileURLWithPath: args[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let library = try JSONDecoder().decode(
            Library.self,
            from: Data(
                contentsOf: URL(fileURLWithPath: english ? "examples/Starter.en.json" : "examples/Starter.json")
            ))
        let order =
            english
            ? [
                "Restate the goal and define success", "Feasibility from first principles",
                "Review progress against the goal",
                "Review a research claim", "Rewrite a prompt",
            ] : ["复述目标，明确验收条件", "从第一性原理判断可行性", "回到最初目标，复盘进展", "科研协作与交叉审阅", "改写提示词，只返回新版"]
        let examples = order.map { title in
            guard let example = library.prompts.first(where: { $0.name == title }) else {
                preconditionFailure("Missing Starter.json example: \(title)")
            }
            return example
        }
        let tour = Tour(
            logo: NSImage(contentsOfFile: "docs/images/icon.png")!, prompts: examples, english: english)
        let sky = bitmap(scale) { landscape() }
        let frames = args.count > 3 ? args.dropFirst(3).compactMap(Int.init) : Array(0..<frameCount)
        for f in frames {
            autoreleasepool {
                let full = bitmap(scale) {
                    image(sky)
                    tour.draw(CGFloat(f % frameCount))
                }
                let target = root.appendingPathComponent(String(format: "%03d.png", f))
                let output = CGImageDestinationCreateWithURL(
                    target as CFURL, UTType.png.identifier as CFString, 1, nil)!
                CGImageDestinationAddImage(output, bitmap(1) { image(full) }, nil)
                precondition(CGImageDestinationFinalize(output))
            }
        }
    }
}
