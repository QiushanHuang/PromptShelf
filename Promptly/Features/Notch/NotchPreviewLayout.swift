import Foundation

/// Uses AppKit screen coordinates, including displays left of or below the main screen.
enum NotchPreviewLayout {
    private static let width: CGFloat = 352
    private static let minimumSideWidth: CGFloat = 260
    private static let gap: CGFloat = 8
    private static let inset: CGFloat = 10

    static func frame(shelf: CGRect, rowMidY: CGFloat, visible: CGRect, preferredHeight: CGFloat) -> CGRect {
        guard !visible.isNull, !visible.isInfinite else { return .zero }
        guard !visible.isEmpty, preferredHeight > 0 else { return CGRect(origin: visible.origin, size: .zero) }
        let bounds = visible.insetBy(dx: min(inset, visible.width / 4), dy: min(inset, visible.height / 4))
        let height = min(preferredHeight, 400, bounds.height)
        let rightEdge = max(bounds.minX, shelf.maxX + gap)
        let leftEdge = min(bounds.maxX, shelf.minX - gap)
        let rightSpace = bounds.maxX - rightEdge
        let leftSpace = leftEdge - bounds.minX
        let sideWidth = min(width, max(rightSpace, leftSpace))
        let below = min(bounds.height, shelf.minY - gap - bounds.minY)
        let above = min(bounds.height, bounds.maxY - shelf.maxY - gap)
        let minimumHeight = min(height, 96)

        // Prefer a full-width right preview, then left. Reserve a sliver of side
        // space only as a last resort on short displays with no vertical room.
        if sideWidth >= minimumSideWidth || (sideWidth > 0 && max(below, above) < minimumHeight) {
            let x = rightSpace >= sideWidth ? rightEdge : leftEdge - sideWidth
            let y = min(max(bounds.minY, rowMidY - height / 2), bounds.maxY - height)
            return CGRect(x: x, y: y, width: sideWidth, height: height)
        }

        let placeAbove = below < minimumHeight && above > below
        let availableHeight = min(height, placeAbove ? above : below)
        guard availableHeight > 0 else { return CGRect(origin: bounds.origin, size: .zero) }
        let availableWidth = min(bounds.width, width)
        let x = min(max(bounds.minX, shelf.midX - availableWidth / 2), bounds.maxX - availableWidth)
        let y = placeAbove ? bounds.maxY - above : bounds.minY + below - availableHeight
        return CGRect(x: x, y: y, width: availableWidth, height: availableHeight)
    }
}
