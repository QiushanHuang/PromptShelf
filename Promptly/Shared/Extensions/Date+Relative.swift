import Foundation

extension Date {
    var relativeFormatted: String {
        relativeFormatted(relativeTo: Date(), locale: L10n.locale)
    }

    func relativeFormatted(relativeTo referenceDate: Date, locale: Locale = .current) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .short
        return formatter.localizedString(for: self, relativeTo: referenceDate)
    }
}
