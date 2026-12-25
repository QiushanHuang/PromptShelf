import AppKit
import XCTest
@testable import Promptly

@MainActor
final class NotchDiagnosticTests: XCTestCase {
    func test_diagnosticsDisabledInTestHost() {
        XCTAssertFalse(NotchDiagnostic.isEnabled)
    }

    func test_monitorOnlyAcceptsTheEntryWindowAndNeverNilWindows() {
        let entry = NSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        let other = NSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        defer { entry.close(); other.close() }
        XCTAssertTrue(NotchDiagnostic.isEntryWindow(entry, entryWindow: entry))
        XCTAssertFalse(NotchDiagnostic.isEntryWindow(other, entryWindow: entry))
        XCTAssertFalse(NotchDiagnostic.isEntryWindow(nil, entryWindow: entry))
        XCTAssertFalse(NotchDiagnostic.isEntryWindow(nil, entryWindow: nil))
        XCTAssertFalse(NotchDiagnostic.isEntryWindow(entry, entryWindow: nil))
    }

    func test_snapshotUsesOnlyOwnedGeometryAndVisibilityMetadata() {
        let entry = NSPanel(
            contentRect: NSRect(x: 100, y: 200, width: 240, height: 36),
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        let control = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 36))
        entry.contentView = control
        defer { entry.close() }
        let details = NotchDiagnostic.entryDetails(window: entry, control: control)
        XCTAssertEqual(details["visible"], "false")
        XCTAssertNotNil(details["controlScreenRect"])
        XCTAssertNotNil(details["onActiveSpace"])
        XCTAssertNotNil(details["occlusionVisible"])
        XCTAssertNil(details["title"])
        XCTAssertNil(details["content"])
    }
}
