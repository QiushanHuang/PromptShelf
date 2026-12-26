import Foundation
import GRDB

enum FolderHierarchyError: LocalizedError, Equatable {
    case missingParent(String)
    case cycle

    var errorDescription: String? {
        switch self {
        case .missingParent:
            L10n.text("上级分类不存在，请重新选择。", "The parent folder no longer exists. Choose another folder.")
        case .cycle:
            L10n.text("不能把分类移动到自身或自己的子分类下。", "You can’t move a folder into itself or one of its subfolders.")
        }
    }
}

enum FolderHierarchy {
    static func orderedEntries(in folders: [Folder]) -> [(folder: Folder, depth: Int)] {
        let children = Dictionary(grouping: folders, by: \.parentId)
        var entries: [(Folder, Int)] = []
        var visited = Set<String>()
        func visit(_ parent: String?, depth: Int) {
            for folder in children[parent, default: []] where visited.insert(folder.id).inserted {
                entries.append((folder, depth))
                visit(folder.id, depth: depth + 1)
            }
        }
        visit(nil, depth: 0)
        return entries
    }

    static func validate(_ folder: Folder, in db: Database) throws {
        var folders = try Folder.fetchAll(db).reduce(into: [String: Folder]()) { $0[$1.id] = $1 }
        folders[folder.id] = folder
        try validate(folders: folders)
    }

    static func validate(folders: [String: Folder]) throws {
        var finished = Set<String>()
        for folder in folders.values {
            var path = Set<String>()
            var currentID: String? = folder.id
            while let id = currentID, !finished.contains(id) {
                guard path.insert(id).inserted else { throw FolderHierarchyError.cycle }
                guard let current = folders[id] else { throw FolderHierarchyError.missingParent(id) }
                currentID = current.parentId
            }
            finished.formUnion(path)
        }
    }
}
