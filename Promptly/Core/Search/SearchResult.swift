import Foundation

struct SearchResult: Identifiable {
    let prompt: Prompt
    let rank: Double
    let folderPath: String?

    var id: String { prompt.id }

    var folderName: String? { folderPath }
}
