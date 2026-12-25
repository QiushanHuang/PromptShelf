import Foundation

extension Date {
    var relativeFormatted: String {
        relativeFormatted(relativeTo: Date())
    }

    func relativeFormatted(relativeTo referenceDate: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: self, relativeTo: referenceDate)
    }
}
