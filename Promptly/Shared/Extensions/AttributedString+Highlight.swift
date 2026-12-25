import SwiftUI

extension AttributedString {
    static func highlighted(
        _ text: String,
        query: String,
        highlightColor: Color = .accentColor
    ) -> AttributedString {
        let tokens = query
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }

        guard !tokens.isEmpty else {
            return AttributedString(text)
        }

        var attributed = AttributedString(text)
        let lowercased = text.lowercased()

        for token in tokens {
            var searchStart = lowercased.startIndex
            while searchStart < lowercased.endIndex,
                  let foundRange = lowercased.range(of: token, range: searchStart..<lowercased.endIndex) {
                if let start = AttributedString.Index(foundRange.lowerBound, within: attributed),
                   let end = AttributedString.Index(foundRange.upperBound, within: attributed) {
                    let range = start..<end
                    attributed[range].foregroundColor = highlightColor
                    attributed[range].inlinePresentationIntent = .stronglyEmphasized
                }
                searchStart = foundRange.upperBound
            }
        }

        return attributed
    }
}
