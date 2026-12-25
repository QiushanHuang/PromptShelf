import Foundation
import GRDB
import XCTest
@testable import Promptly

final class DatabaseBackupTests: XCTestCase {
    func test_backupPublishesReadableSnapshotOverOldExport() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("Backup.sqlite")
        try Data("old export".utf8).write(to: target)

        let database = try TestDatabaseHelper.makeTestDatabase()
        try await database.write { db in
            var prompt = Prompt(name: "Saved", content: "Full body")
            try prompt.insert(db)
        }
        try await DatabaseBackup.export(from: database, to: target)

        let reopened = try DatabaseQueue(path: target.path)
        let contents = try await reopened.read { try Prompt.fetchAll($0).map(\.content) }
        XCTAssertEqual(contents, ["Full body"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["Backup.sqlite"])
    }

    func test_failedSnapshotPreservesPreviousExportAndCleansStaging() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("Backup.sqlite")
        let previous = Data("old export".utf8)
        try previous.write(to: target)

        let database = try TestDatabaseHelper.makeTestDatabase()
        try database.close()
        do {
            try await DatabaseBackup.export(from: database, to: target)
            XCTFail("Closed source cannot be backed up")
        } catch {
            XCTAssertEqual(try Data(contentsOf: target), previous)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["Backup.sqlite"])
        }
    }

    func test_backupRejectsProtectedDestinationAliasAndExistingJournal() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Prompts.sqlite")
        let alias = directory.appendingPathComponent("Alias.sqlite")
        let destination = directory.appendingPathComponent("Another.sqlite")
        let reader = try DatabaseQueue(path: source.path)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
        do {
            try await DatabaseBackup.export(from: reader, to: alias, protecting: [source])
            XCTFail("A link to the live database must not be offered for replacement")
        } catch DatabaseBackup.ExportError.reservedDestination { }

        try Data().write(to: URL(fileURLWithPath: destination.path + "-wal"))
        do {
            try await DatabaseBackup.export(from: reader, to: destination)
            XCTFail("A destination with a journal must not be replaced")
        } catch DatabaseBackup.ExportError.destinationInUse { }
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }
}
