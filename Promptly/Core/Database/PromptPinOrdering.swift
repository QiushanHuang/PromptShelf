import Foundation
import GRDB

/// Database-only pin operations; each caller owns the surrounding write transaction.
enum PromptPinOrdering {
    static func nextRank(in db: Database) throws -> Int {
        let maximum = try Int.fetchOne(db, sql: "SELECT MAX(pinOrder) FROM prompts WHERE isFavorite = 1") ?? -1
        guard maximum < Int.max else {
            let ids = try String.fetchAll(
                db, sql: "SELECT id FROM prompts WHERE isFavorite = 1 ORDER BY \(Prompt.pinOrderingSQL)"
            )
            for (index, id) in ids.enumerated() {
                try db.execute(sql: "UPDATE prompts SET pinOrder = ? WHERE id = ?", arguments: [index, id])
            }
            return ids.count
        }
        return maximum + 1
    }

    static func assignMissingRanks(in db: Database) throws {
        let ids = try String.fetchAll(
            db, sql: "SELECT id FROM prompts WHERE isFavorite = 1 AND pinOrder IS NULL ORDER BY name COLLATE NOCASE, id"
        )
        for id in ids {
            let rank = try nextRank(in: db)
            try db.execute(sql: "UPDATE prompts SET pinOrder = ? WHERE id = ?", arguments: [rank, id])
        }
        try db.execute(sql: "UPDATE prompts SET pinOrder = NULL WHERE isFavorite = 0")
    }
}
