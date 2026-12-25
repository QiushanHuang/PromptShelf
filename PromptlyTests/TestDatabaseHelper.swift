import Foundation
import GRDB
@testable import Promptly

enum TestDatabaseHelper {
    static func makeTestDatabase() throws -> DatabaseQueue {
        let queue = try DatabaseQueue(configuration: Configuration())
        try DatabaseManager.migrator.migrate(queue)
        return queue
    }
}
