import Darwin
import Foundation
import GRDB

enum DatabaseBackup {
    enum ExportError: LocalizedError {
        case reservedDestination
        case destinationInUse

        var errorDescription: String? {
            switch self {
            case .reservedDestination:
                L10n.text(
                    "请选择提示词库和恢复文件之外的备份位置。",
                    "Choose a backup location separate from the prompt library and its restore files."
                )
            case .destinationInUse:
                L10n.text(
                    "目标旁有数据库日志文件。请另存为新文件。",
                    "Database journal files exist at this location. Save the backup under a new name."
                )
            }
        }
    }

    static func export(
        from reader: any DatabaseReader,
        to destination: URL,
        protecting protectedURLs: [URL] = []
    ) async throws {
        try await Task.detached(priority: .utility) {
            try writeSnapshot(from: reader, to: destination, protecting: protectedURLs)
        }.value
    }

    private static func writeSnapshot(
        from reader: any DatabaseReader,
        to destination: URL,
        protecting protectedURLs: [URL]
    ) throws {
        let manager = FileManager.default
        try validate(destination, protecting: protectedURLs)

        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent(".promptshelf-backup-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(
            at: staging,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? manager.removeItem(at: staging) }

        let snapshot = staging.appendingPathComponent("snapshot.sqlite")
        try copyDatabase(from: reader, to: snapshot)

        // Staging beside the destination keeps the final rename on one volume.
        // A failed backup or rename leaves any previously exported file intact.
        try validate(destination, protecting: protectedURLs)
        try publish(snapshot, at: destination)
    }

    private static func validate(_ target: URL, protecting protectedURLs: [URL]) throws {
        let resolved = target.resolvingSymlinksInPath().standardizedFileURL
        let targetIdentifier = fileIdentifier(at: resolved)
        for reserved in protectedURLs {
            let canonical = reserved.resolvingSymlinksInPath().standardizedFileURL
            if resolved == canonical || targetIdentifier?.isEqual(fileIdentifier(at: canonical)) == true {
                throw ExportError.reservedDestination
            }
        }

        let sidecars = ["-wal", "-shm", "-journal"]
        if sidecars.contains(where: { FileManager.default.fileExists(atPath: target.path + $0) }) {
            throw ExportError.destinationInUse
        }
    }

    private static func fileIdentifier(at url: URL) -> (any NSObjectProtocol)? {
        try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
    }

    private static func copyDatabase(from reader: any DatabaseReader, to snapshot: URL) throws {
        let writer = try DatabaseQueue(path: snapshot.path)
        try reader.backup(to: writer)
        try writer.close()
    }

    private static func publish(_ snapshot: URL, at destination: URL) throws {
        try snapshot.withUnsafeFileSystemRepresentation { source in
            try destination.withUnsafeFileSystemRepresentation { target in
                guard let source, let target else { throw POSIXError(.EINVAL) }
                if rename(source, target) != 0 {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
        }
    }
}
