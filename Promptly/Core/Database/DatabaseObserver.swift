import Foundation
import GRDB

final class DatabaseObserver {
    private let dbWriter: any DatabaseWriter

    init(dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter) {
        self.dbWriter = dbWriter
    }

    func observeLibraryChanges() -> ValueObservation<ValueReducers.Fetch<Void>> {
        ValueObservation.tracking(region: Prompt.all(), Folder.all()) { _ in () }
    }

    // Do not wake WebKit for lastUsedAt or useCount. The two quick panels
    // still observe those columns for their "最近使用" filter.
    func observeWorkspaceChanges() -> ValueObservation<ValueReducers.Fetch<Void>> {
        let columns = Prompt.select(
            Prompt.Columns.id,
            Prompt.Columns.name,
            Prompt.Columns.content,
            Prompt.Columns.tagsJSON,
            Prompt.Columns.folderId,
            Prompt.Columns.updatedAt,
            Prompt.Columns.isFavorite,
            Prompt.Columns.pinOrder
        )
        return ValueObservation.tracking(region: columns, Folder.all()) { _ in () }
    }

    func observeLibraryFolders() -> ValueObservation<ValueReducers.Fetch<[Folder]>> {
        ValueObservation.tracking(region: Prompt.all(), Folder.all()) { db in
            try Folder.order(Folder.Columns.sortOrder, Folder.Columns.name).fetchAll(db)
        }
    }

    func observeAllPrompts() -> ValueObservation<ValueReducers.Fetch<[Prompt]>> {
        ValueObservation.tracking { db in
            try Prompt
                .order(Prompt.Columns.updatedAt.desc)
                .fetchAll(db)
        }
    }

    func observePrompts(inFolder folderId: String) -> ValueObservation<ValueReducers.Fetch<[Prompt]>> {
        ValueObservation.tracking { db in
            try Prompt
                .filter(Prompt.Columns.folderId == folderId)
                .order(Prompt.Columns.name.asc)
                .fetchAll(db)
        }
    }

    func observeFolders() -> ValueObservation<ValueReducers.Fetch<[Folder]>> {
        ValueObservation.tracking { db in
            try Folder
                .order(Folder.Columns.sortOrder.asc, Folder.Columns.name.asc)
                .fetchAll(db)
        }
    }

    func observeRecentPrompts(limit: Int = 10) -> ValueObservation<ValueReducers.Fetch<[Prompt]>> {
        ValueObservation.tracking { db in
            try Prompt
                .order(Prompt.Columns.lastUsedAt.desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func observeFavorites() -> ValueObservation<ValueReducers.Fetch<[Prompt]>> {
        ValueObservation.tracking { db in
            try Prompt
                .filter(Prompt.Columns.isFavorite == true)
                .order(sql: Prompt.pinOrderingSQL)
                .fetchAll(db)
        }
    }
}
