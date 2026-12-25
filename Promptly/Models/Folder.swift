import Foundation
import GRDB

struct Folder: Codable, FetchableRecord, MutablePersistableRecord, Identifiable {
    static let databaseTableName = "folders"

    var id: String
    var name: String
    var parentId: String?
    var sortOrder: Int
    var color: String?
    var createdAt: Date
    var updatedAt: Date

    // MARK: - Columns

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let name = Column(CodingKeys.name)
        static let parentId = Column(CodingKeys.parentId)
        static let sortOrder = Column(CodingKeys.sortOrder)
        static let color = Column(CodingKeys.color)
        static let createdAt = Column(CodingKeys.createdAt)
        static let updatedAt = Column(CodingKeys.updatedAt)
    }

    // MARK: - Associations

    static let prompts = hasMany(Prompt.self)
    static let children = hasMany(
        Folder.self,
        key: "children",
        using: ForeignKey(["parentId"])
    )
    static let parent = belongsTo(
        Folder.self,
        key: "parent",
        using: ForeignKey(["parentId"])
    )

    // MARK: - Initializers

    init(
        id: String = UUID().uuidString,
        name: String,
        parentId: String? = nil,
        sortOrder: Int = 0,
        color: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.parentId = parentId
        self.sortOrder = sortOrder
        self.color = color
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
