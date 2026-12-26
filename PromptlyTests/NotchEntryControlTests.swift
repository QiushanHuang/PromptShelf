import AppKit
import XCTest
@testable import Promptly

@MainActor
final class NotchEntryControlTests: XCTestCase {
    func test_idleEntryDoesNotDisplayAPermanentBrandPlate() {
        let button = makeButton()
        XCTAssertEqual(button.title, "")
    }

    func test_cameraEntryIsUnpaintedAtRestAndHintDisappearsOnExit() throws {
        let button = makeButton()
        XCTAssertEqual(try grabberOpacity(button), 0)
        button.mouseEntered(with: try trackingEvent(.mouseEntered))
        XCTAssertGreaterThan(try grabberOpacity(button), 0)
        button.mouseExited(with: try trackingEvent(.mouseExited))
        XCTAssertEqual(try grabberOpacity(button), 0)
    }

    func test_firstClickDoesNotRequireKeyboardFocus() {
        let button = makeButton()
        XCTAssertEqual(button.intrinsicContentSize, NSSize(width: 200, height: 36))
        XCTAssertTrue(button.acceptsFirstMouse(for: nil))
        XCTAssertFalse(button.acceptsFirstResponder)
        XCTAssertTrue(button.refusesFirstResponder)
    }

    func test_fullVisiblePlateHitsAndSurroundingSpaceDoesNot() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let button = makeButton()
        button.setFrameOrigin(NSPoint(x: 30, y: 20))
        container.addSubview(button)
        for point in [NSPoint(x: 40, y: 38), NSPoint(x: 130, y: 38), NSPoint(x: 220, y: 38)] {
            XCTAssertTrue(button.hitTest(point) === button)
        }
        XCTAssertNil(button.hitTest(NSPoint(x: 29, y: 38)))
        XCTAssertNil(button.hitTest(NSPoint(x: 231, y: 38)))
        XCTAssertNil(button.hitTest(NSPoint(x: 130, y: 57)))
    }

    func test_clickAndAccessiblePressShareNamedAction() {
        var activations = 0
        let button = NotchEntryControl(size: .init(width: 200, height: 36), usesNotchStyle: true) {
            activations += 1
        }
        button.performClick(nil)
        XCTAssertEqual(activations, 1)
        XCTAssertEqual(button.accessibilityLabel(), L10n.isEnglish ? "Open PromptShelf" : "打开 PromptShelf")
        XCTAssertEqual(button.accessibilityIdentifier(), "notch.openLauncher")
        button.isEnabled = false
        button.performClick(nil)
        XCTAssertEqual(activations, 1)
    }

    func test_externalDisplayKeepsTheDimGrabberAndHoverFeedback() throws {
        let button = NotchEntryControl(size: .init(width: 80, height: 10), usesNotchStyle: false, onActivate: {})
        let idle = try grabberOpacity(button)
        button.mouseEntered(with: try trackingEvent(.mouseEntered))
        let hovered = try grabberOpacity(button)
        button.mouseExited(with: try trackingEvent(.mouseExited))
        let resting = try grabberOpacity(button)
        XCTAssertGreaterThan(idle, 0)
        XCTAssertLessThanOrEqual(idle, 0.2)
        XCTAssertGreaterThan(hovered, idle)
        XCTAssertLessThanOrEqual(hovered, 0.5)
        XCTAssertEqual(resting, idle, accuracy: 0.01)
        XCTAssertTrue(button.acceptsFirstMouse(for: nil))
    }

    func test_systemCameraGapBoundsTheEntireHitArea() throws {
        for screen in NSScreen.screens {
            let geometry = NotchShelfGeometry(screen: screen)
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
                  screen.safeAreaInsets.top > 0 else {
                XCTAssertNil(geometry.cameraFrame)
                continue
            }
            XCTAssertEqual(geometry.closedFrame.minX, left.maxX)
            XCTAssertEqual(geometry.closedFrame.maxX, right.minX)
            XCTAssertEqual(geometry.closedFrame.height, screen.safeAreaInsets.top.rounded(.up) + 1)
            XCTAssertLessThan(geometry.closedFrame.height - screen.safeAreaInsets.top, 2)
        }
    }

    private func grabberOpacity(_ button: NotchEntryControl) throws -> CGFloat {
        let image = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(button.bounds.width),
            pixelsHigh: Int(button.bounds.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: image))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        NSColor.clear.setFill()
        button.bounds.fill(using: .copy)
        button.draw(button.bounds)
        XCTAssertEqual(try XCTUnwrap(image.colorAt(x: 10, y: 2)).alphaComponent, 0)
        let middle = Int(button.bounds.midX)
        let alphas = try (0..<image.pixelsHigh).map { row in
            try XCTUnwrap(image.colorAt(x: middle, y: row)).alphaComponent
        }
        return alphas.max() ?? 0
    }

    private func trackingEvent(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.enterExitEvent(
            with: type,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            trackingNumber: 0,
            userData: nil
        ))
    }

    private func makeButton() -> NotchEntryControl {
        NotchEntryControl(size: .init(width: 200, height: 36), usesNotchStyle: true, onActivate: {})
    }
}
