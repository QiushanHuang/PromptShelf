import XCTest
@testable import Promptly

final class NotchPreviewLayoutTests: XCTestCase {
    func test_prefersRightSideAndCentersOnHoveredRowOnNegativeDisplay() {
        let shelf = CGRect(x: -976, y: -312, width: 440, height: 312)
        let visible = CGRect(x: -1512, y: -900, width: 1512, height: 868)
        let preview = NotchPreviewLayout.frame(shelf: shelf, rowMidY: -220, visible: visible, preferredHeight: 120)

        XCTAssertEqual(preview, CGRect(x: -528, y: -280, width: 352, height: 120))
    }

    func test_usesFullWidthLeftBeforeNarrowRightAndAvoidsMenuBar() {
        let shelf = CGRect(x: 600, y: 488, width: 440, height: 312)
        let visible = CGRect(x: 0, y: 40, width: 1360, height: 728)
        let preview = NotchPreviewLayout.frame(shelf: shelf, rowMidY: 730, visible: visible, preferredHeight: 900)

        XCTAssertEqual(preview.maxX, shelf.minX - 8)
        XCTAssertEqual(preview.maxY, visible.maxY - 10)
        XCTAssertEqual(preview.size, CGSize(width: 352, height: 400))
    }

    func test_takesWiderAvailableSideBeforeGoingBelow() {
        let visible = CGRect(x: 0, y: 54, width: 1080, height: 640)
        for x: CGFloat in [280, 360] {
            let shelf = CGRect(x: x, y: 388, width: 440, height: 312)
            let preview = NotchPreviewLayout.frame(shelf: shelf, rowMidY: 456, visible: visible, preferredHeight: 190)
            XCTAssertEqual(preview.width, 342)
            XCTAssertEqual(preview.midY, 456)
            if x == 280 {
                XCTAssertEqual(preview.minX, shelf.maxX + 8)
            } else {
                XCTAssertEqual(preview.maxX, shelf.minX - 8)
            }
        }
    }

    func test_narrowScreenPlacesPreviewBelowShelfAndTrimsHeightAtDock() {
        let shelf = CGRect(x: 200, y: 328, width: 440, height: 312)
        let visible = CGRect(x: 0, y: 60, width: 840, height: 548)
        let preview = NotchPreviewLayout.frame(shelf: shelf, rowMidY: 410, visible: visible, preferredHeight: 300)

        XCTAssertEqual(preview, CGRect(x: 244, y: 70, width: 352, height: 250))
    }

    func test_smallSecondaryScreenCannotPlaceOffscreenOrOverShelf() {
        let visible = CGRect(x: -700, y: 700, width: 320, height: 640)
        let shelf = CGRect(x: -820, y: 728, width: 440, height: 312)
        let preview = NotchPreviewLayout.frame(shelf: shelf, rowMidY: 980, visible: visible, preferredHeight: 172)

        XCTAssertEqual(preview, CGRect(x: -690, y: 1048, width: 300, height: 172))
    }

    func test_shortScreenClampsRowToVisibleSpaceAndShrinksPreview() {
        let visible = CGRect(x: 700, y: -270, width: 900, height: 210)
        let shelf = CGRect(x: 930, y: -312, width: 440, height: 312)
        let preview = NotchPreviewLayout.frame(shelf: shelf, rowMidY: -300, visible: visible, preferredHeight: 500)

        XCTAssertEqual(preview, CGRect(x: 1378, y: -260, width: 212, height: 190))
    }

    func test_noUsableSpaceReturnsEmptyFrame() {
        let shelf = CGRect(x: 0, y: 0, width: 440, height: 312)
        let tiny = CGRect(x: 100, y: 50, width: 12, height: 10)
        for visible in [tiny, .zero, .null, .infinite] {
            let frame = NotchPreviewLayout.frame(shelf: shelf, rowMidY: 130, visible: visible, preferredHeight: 320)
            XCTAssertTrue(frame.isEmpty)
        }
        let large = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertTrue(NotchPreviewLayout.frame(shelf: shelf, rowMidY: 130, visible: large, preferredHeight: 0).isEmpty)
    }
}
