import AppKit
import XCTest
@testable import Promptly

@MainActor
final class NotchShelfWindowTests: XCTestCase {
    func test_previewCannotTakeKeyboardOrMainWindowOwnership() {
        let panel = NotchShelfWindow()
        defer { panel.close() }

        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))

        panel.allowsKeyboard = true
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        panel.allowsKeyboard = false
        XCTAssertFalse(panel.canBecomeKey)
    }

    func test_markedTextRetainsReturnEscapeAndCandidateArrows() throws {
        let panel = NotchShelfWindow()
        panel.allowsKeyboard = true
        defer { panel.contentView = nil; panel.close() }
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 36))
        panel.contentView = editor
        XCTAssertTrue(panel.makeFirstResponder(editor))
        editor.setMarkedText(
            "zhong",
            selectedRange: NSRange(location: 5, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        var routedKeys: [UInt16] = []
        panel.onKey = { key, _ in routedKeys.append(key) }

        for key: UInt16 in [36, 53, 125, 126] {
            XCTAssertFalse(panel.performKeyEquivalent(with: try event(key, window: panel)))
        }
        XCTAssertTrue(routedKeys.isEmpty)

        editor.unmarkText()
        XCTAssertTrue(panel.performKeyEquivalent(with: try event(125, window: panel)))
        XCTAssertEqual(routedKeys, [125])
    }

    func test_onlyUnmodifiedNavigationAndShiftReturnReachShelfCommands() throws {
        let panel = NotchShelfWindow()
        defer { panel.close() }
        var routedKeys: [UInt16] = []
        var shiftedReturn = false
        panel.onKey = { key, shift in
            routedKeys.append(key)
            if key == 36 { shiftedReturn = shift }
        }

        for modifier: NSEvent.ModifierFlags in [.command, .control, .option] {
            _ = panel.performKeyEquivalent(with: try event(125, modifiers: modifier, window: panel))
        }
        XCTAssertTrue(routedKeys.isEmpty)
        XCTAssertTrue(panel.performKeyEquivalent(with: try event(36, modifiers: .shift, window: panel)))
        XCTAssertTrue(shiftedReturn)
        XCTAssertEqual(routedKeys, [36])
    }

    func test_quickCopyRequiresCommandAndIgnoresCompositionAndHeldKeys() throws {
        let panel = NotchShelfWindow()
        panel.allowsKeyboard = true
        defer { panel.contentView = nil; panel.close() }
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 36))
        panel.contentView = field
        XCTAssertTrue(panel.makeFirstResponder(field))
        var slots = [Int]()
        panel.onQuickCopy = { slots.append($0) }
        for key in 1...5 {
            let keyDown = try event(18, modifiers: .command, window: panel, text: String(key))
            XCTAssertTrue(panel.performKeyEquivalent(with: keyDown))
        }
        _ = panel.performKeyEquivalent(with: try event(18, modifiers: .command, window: panel, text: "6"))
        _ = panel.performKeyEquivalent(with: try event(18, window: panel, text: "1"))
        _ = panel.performKeyEquivalent(with: try event(18, modifiers: [.shift, .command], window: panel, text: "1"))
        _ = panel.performKeyEquivalent(with: try event(18, modifiers: .command, window: panel, text: "1", held: true))
        field.setMarkedText(
            "an",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertFalse(panel.performKeyEquivalent(with: try event(18, modifiers: .command, window: panel, text: "1")))
        XCTAssertEqual(slots, [0, 1, 2, 3, 4])
    }

    func test_cameraEdgesFitTheMeasuredRetinaGapOnAShiftedDisplay() {
        let geometry = NotchShelfGeometry(
            screenFrame: CGRect(x: -1512, y: -100, width: 1512, height: 982),
            safeTop: 32,
            left: CGRect(x: -1512, y: 850, width: 663.5, height: 32),
            right: CGRect(x: -663.5, y: 850, width: 663.5, height: 32)
        )

        XCTAssertEqual(geometry.closedFrame.maxY, 882)
        XCTAssertEqual(geometry.closedFrame.midX, -756)
        XCTAssertEqual(geometry.closedFrame.minY, 849)
        XCTAssertEqual(geometry.closedFrame.size, CGSize(width: 185, height: 33))
        XCTAssertEqual(geometry.closedFrame.minX, -848.5)
        XCTAssertEqual(geometry.closedFrame.maxX, -663.5)
        XCTAssertEqual(geometry.expandedFrame.maxY, geometry.closedFrame.maxY)
        XCTAssertEqual(geometry.expandedFrame.midX, geometry.closedFrame.midX)
        XCTAssertEqual(geometry.expandedFrame.size, CGSize(width: 440, height: 312))
    }

    func test_asymmetricMenuAreasDetermineTheAnchorAndNoPaddingIsAdded() {
        let screen = CGRect(x: 1024, y: 120, width: 1800, height: 1080)
        let left = CGRect(x: 1024, y: 1162, width: 780, height: 38)
        let right = CGRect(x: 1996, y: 1162, width: 828, height: 38)
        let geometry = NotchShelfGeometry(screenFrame: screen, safeTop: 38, left: left, right: right)
        XCTAssertEqual(geometry.closedFrame, CGRect(x: 1804, y: 1161, width: 192, height: 39))
        XCTAssertEqual(geometry.expandedFrame.midX, 1900)
        XCTAssertNil(NotchShelfGeometry(screenFrame: screen, safeTop: 38, left: right, right: left).cameraFrame)
        XCTAssertNil(NotchShelfGeometry(screenFrame: screen, safeTop: 0, left: left, right: right).cameraFrame)
    }

    func test_externalDisplayUsesSmallHandleWithoutPhantomCameraSpace() {
        let geometry = NotchShelfGeometry(
            screenFrame: CGRect(x: 1440, y: 300, width: 1920, height: 1080), safeTop: 0
        )

        XCTAssertEqual(geometry.closedFrame.size, CGSize(width: 80, height: 10))
        XCTAssertEqual(geometry.closedFrame.midX, 2400)
        XCTAssertEqual(geometry.closedFrame.maxY, 1380)
        XCTAssertEqual(geometry.expandedFrame.size, CGSize(width: 440, height: 286))
        XCTAssertEqual(geometry.expandedFrame.maxY, geometry.closedFrame.maxY)
    }

    private func event(
        _ key: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        window: NSWindow,
        text: String = "",
        held: Bool = false
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: text,
            charactersIgnoringModifiers: text,
            isARepeat: held,
            keyCode: key
        ))
    }
}
