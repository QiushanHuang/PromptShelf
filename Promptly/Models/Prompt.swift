import Foundation
import GRDB

struct Prompt: Codable, FetchableRecord, MutablePersistableRecord, Hashable, Identifiable {
    static let databaseTableName = "prompts"

    var id: String
    var name: String
    var content: String
    var folderId: String?
    var tagsJSON: String
    var useCount: Int
    var lastUsedAt: Date?
    var isFavorite: Bool
    var pinOrder: Int?
    var createdAt: Date
    var updatedAt: Date

    // MARK: - Columns

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let name = Column(CodingKeys.name)
        static let content = Column(CodingKeys.content)
        static let folderId = Column(CodingKeys.folderId)
        static let tagsJSON = Column(CodingKeys.tagsJSON)
        static let useCount = Column(CodingKeys.useCount)
        static let lastUsedAt = Column(CodingKeys.lastUsedAt)
        static let isFavorite = Column(CodingKeys.isFavorite)
        static let pinOrder = Column(CodingKeys.pinOrder)
        static let createdAt = Column(CodingKeys.createdAt)
        static let updatedAt = Column(CodingKeys.updatedAt)
    }

    // Stable fallback also supports older imports that have favorites without an explicit rank.
    static let pinOrderingSQL = "COALESCE(pinOrder, 2147483647), name COLLATE NOCASE, id"
    static let libraryOrderingSQL = """
        isFavorite DESC,
        CASE WHEN isFavorite THEN COALESCE(pinOrder, 2147483647) END,
        CASE WHEN isFavorite THEN name END COLLATE NOCASE,
        CASE WHEN isFavorite THEN id END,
        lastUsedAt DESC, useCount DESC, updatedAt DESC, id
        """

    // MARK: - Associations

    static let folder = belongsTo(Folder.self)

    // MARK: - Computed Properties

    var tags: [String] {
        get {
            guard let data = tagsJSON.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([String].self, from: data) else {
                return []
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue),
               let json = String(data: data, encoding: .utf8) {
                tagsJSON = json
            } else {
                tagsJSON = "[]"
            }
        }
    }

    // MARK: - Initializers

    init(
        id: String = UUID().uuidString,
        name: String,
        content: String,
        folderId: String? = nil,
        tags: [String] = [],
        useCount: Int = 0,
        lastUsedAt: Date? = nil,
        isFavorite: Bool = false,
        pinOrder: Int? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.content = content
        self.folderId = folderId
        self.useCount = useCount
        self.lastUsedAt = lastUsedAt
        self.isFavorite = isFavorite
        self.pinOrder = pinOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt

        if let data = try? JSONEncoder().encode(tags),
           let json = String(data: data, encoding: .utf8) {
            self.tagsJSON = json
        } else {
            self.tagsJSON = "[]"
        }
    }
}

extension Prompt {
    static func == (lhs: Prompt, rhs: Prompt) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
