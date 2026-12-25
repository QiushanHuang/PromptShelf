import XCTest
import SwiftUI
@testable import Promptly

final class AttributedStringHighlightTests: XCTestCase {
    func test_highlighted_emptyQuery_returnsUnmodifiedText() {
        let input = "Hello World"
        let result = AttributedString.highlighted(input, query: "")

        XCTAssertEqual(String(result.characters), input)
        XCTAssertEqual(highlightRunCount(in: result), 0)
    }

    func test_highlighted_matchingToken_appliesHighlightIntent() {
        let result = AttributedString.highlighted("Hello World", query: "hello")

        XCTAssertGreaterThanOrEqual(highlightRunCount(in: result), 1)
    }

    func test_highlighted_multipleTokens_highlightsAllMatches() {
        let result = AttributedString.highlighted("Hello Swift World", query: "hello world")

        XCTAssertGreaterThanOrEqual(highlightRunCount(in: result), 2)
    }

    func test_highlighted_caseInsensitive_matchesUppercaseText() {
        let result = AttributedString.highlighted("SWIFT", query: "swift")

        XCTAssertGreaterThanOrEqual(highlightRunCount(in: result), 1)
    }

    func test_highlighted_overlappingPotentialMatches_handlesSequentialSearchSafely() {
        let result = AttributedString.highlighted("bananana", query: "ana")

        XCTAssertGreaterThanOrEqual(highlightRunCount(in: result), 1)
    }

    private func highlightRunCount(in attributed: AttributedString) -> Int {
        attributed.runs.reduce(into: 0) { count, run in
            if run.inlinePresentationIntent == .stronglyEmphasized {
                count += 1
            }
        }
    }
}
