import XCTest
@testable import Promptly

final class DateRelativeTests: XCTestCase {
    func test_relativeFormatted_withReferenceDate_matchesRelativeFormatterOutput() {
        let referenceDate = Date(timeIntervalSince1970: 1_700_000_000)
        let targetDate = referenceDate.addingTimeInterval(-86_400)

        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        let expected = formatter.localizedString(for: targetDate, relativeTo: referenceDate)

        let result = targetDate.relativeFormatted(relativeTo: referenceDate)
        XCTAssertEqual(result, expected)
    }

    func test_relativeFormatted_property_usesCurrentDateAndReturnsNonEmpty() {
        let now = Date()
        let result = now.relativeFormatted
        XCTAssertFalse(result.isEmpty)
    }
}
