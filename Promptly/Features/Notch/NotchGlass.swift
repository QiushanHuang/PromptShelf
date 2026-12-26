import DynamicNotchKit
import SwiftUI

/// The camera area stays dark. Only the edge and the usable part of the
/// window take on the desktop's tint. Keep the glass behind the controls.
struct NotchGlass<Outline: Shape>: View {
    let shape: Outline
    var cap: CGFloat = 0
    var idle = false
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        ZStack {
            if solid {
                shape.fill(Color(white: idle ? 0.015 : 0.095))
            } else {
                material
                shape.fill(LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.08, blue: 0.10).opacity(idle ? 0.12 : 0.19),
                        .black.opacity(idle ? 0.22 : 0.29),
                        Color(red: 0.03, green: 0.16, blue: 0.15).opacity(0.24)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            }
            if cap > 0 {
                GeometryReader { proxy in
                    let height = max(1, proxy.size.height)
                    let tint = min(1, cap / height)
                    // Keep the fallback handle dark over bright desktops.
                    shape.fill(LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(idle ? 0.99 : 0.86), location: tint * 0.62),
                            .init(color: .black.opacity(idle ? 0.95 : 0.30), location: tint),
                            .init(
                                color: idle ? .black.opacity(0.91) : .clear,
                                location: min(1, tint + 56 / height)
                            )
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                }
            }
            if !idle {
                shape.stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(cap > 0 ? 0 : 0.30),
                            .white.opacity(0.12),
                            .white.opacity(cap > 0 ? 0.07 : 0.28)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            }
        }
        .environment(\.colorScheme, .dark)
        // A nonactivating panel needs a continuous input surface. Making
        // its glass click-through also passes wheel gestures between glyphs
        // to the app below, before NSWindow can dispatch them.
        .clipShape(shape)
        .contentShape(shape)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var material: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular.tint(.black.opacity(idle ? 0.6 : 0.24)), in: shape)
        } else {
            ShelfWindowFrost()
                .overlay(Color.black.opacity(idle ? 0.76 : 0.44))
        }
    }
}

extension NotchShelfGeometry {
    var restingShape: NotchShape {
        let height = closedFrame.height
        return NotchShape(
            topCornerRadius: min(7, height * 0.27),
            bottomCornerRadius: min(20, height * 0.63)
        )
    }
}
