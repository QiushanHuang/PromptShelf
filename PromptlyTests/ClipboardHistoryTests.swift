import XCTest
@testable import Promptly

@MainActor
final class ClipboardHistoryTests: XCTestCase {
    func test_items_initiallyEmpty() {
        let sut = ClipboardHistory(maxItems: 10, now: { Date(timeIntervalSince1970: 1) })
        XCTAssertTrue(sut.items.isEmpty)
    }

    func test_record_addsItemToFront() {
        let sut = ClipboardHistory(maxItems: 10, now: { Date(timeIntervalSince1970: 1) })

        sut.record(id: "1", name: "A", content: "Alpha")

        XCTAssertEqual(sut.items.count, 1)
        XCTAssertEqual(sut.items.first?.id, "1")
        XCTAssertEqual(sut.items.first?.name, "A")
        XCTAssertEqual(sut.items.first?.content, "Alpha")
    }

    func test_record_duplicateId_movesToFrontAndReplaces() {
        let sut = ClipboardHistory(maxItems: 10, now: { Date(timeIntervalSince1970: 1) })

        sut.record(id: "dup", name: "First", content: "One")
        sut.record(id: "other", name: "Other", content: "Two")
        sut.record(id: "dup", name: "Updated", content: "Three")

        XCTAssertEqual(sut.items.count, 2)
        XCTAssertEqual(sut.items.first?.id, "dup")
        XCTAssertEqual(sut.items.first?.name, "Updated")
        XCTAssertEqual(sut.items.first?.content, "Three")
    }

    func test_record_limitsToConfiguredMaxItems() {
        let sut = ClipboardHistory(maxItems: 3, now: { Date(timeIntervalSince1970: 1) })

        for index in 0..<6 {
            sut.record(id: "\(index)", name: "P\(index)", content: "C\(index)")
        }

        XCTAssertEqual(sut.items.count, 3)
        XCTAssertEqual(sut.items.map(\.id), ["5", "4", "3"])
    }
}
