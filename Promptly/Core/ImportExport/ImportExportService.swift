import Foundation
import GRDB
import OSLog

final class ImportExportService {
    private let dbWriter: any DatabaseWriter
    private let logger = Logger(subsystem: "Promptly", category: "ImportExport")

    init(dbWriter: any DatabaseWriter = DatabaseManager.shared.dbWriter) {
        self.dbWriter = dbWriter
    }

    // MARK: - Export Schema

    struct ExportSchema: Codable {
        let schemaVersion: Int
        let exportedAt: Date
        let folders: [Folder]
        let prompts: [Prompt]
    }

    enum DuplicateHandling: String, CaseIterable, Identifiable {
        case skip
        case replace

        var id: String { rawValue }
    }

    enum ImportError: LocalizedError, Equatable {
        case unsupportedSchemaVersion(Int)
        case unsupportedFileType
        case invalidTextEncoding
        case csvInvalidUTF8
        case csvMalformed(record: Int)
        case csvShortRow(record: Int, expected: Int, actual: Int)
        case csvMissingRequiredHeader(name: String, record: Int)
        case csvEmptyRequiredValue(name: String, record: Int)

        var errorDescription: String? {
            switch self {
            case let .unsupportedSchemaVersion(version):
                L10n.text("不支持此导出文件的格式版本（\(version)）。", "Unsupported export format version \(version).")
            case .unsupportedFileType:
                L10n.text("不支持此文件类型。", "This file type isn’t supported.")
            case .invalidTextEncoding:
                L10n.text("请使用 UTF-8 编码的文件。", "Use a UTF-8 encoded file.")
            case .csvInvalidUTF8:
                L10n.text("请使用 UTF-8 编码的 CSV 文件。", "Use a UTF-8 encoded CSV file.")
            case let .csvMalformed(record):
                L10n.text("CSV 第 \(record) 条记录的引号格式有误。", "Invalid quoting in CSV record \(record).")
            case let .csvShortRow(record, expected, actual):
                L10n.text(
                    "CSV 第 \(record) 条记录有 \(actual) 个字段，至少需要 \(expected) 个。",
                    "CSV record \(record) has \(actual) \(actual == 1 ? "field" : "fields"). "
                        + "At least \(expected) are required."
                )
            case let .csvMissingRequiredHeader(name, record):
                L10n.text(
                    "CSV 第 \(record) 条记录缺少必填列“\(name)”的列名。",
                    "CSV record \(record) is missing the required “\(name)” header."
                )
            case let .csvEmptyRequiredValue(name, record):
                L10n.text(
                    "CSV 第 \(record) 条记录的必填字段“\(name)”为空。",
                    "The required “\(name)” field in CSV record \(record) is empty."
                )
            }
        }
    }

    // MARK: - Export

    func exportJSON() async throws -> Data {
        let (folders, prompts) = try await dbWriter.read { db in
            let folders = try Folder.order(Folder.Columns.sortOrder.asc).fetchAll(db)
            let prompts = try Prompt.order(Prompt.Columns.name.asc).fetchAll(db)
            return (folders, prompts)
        }

        let export = ExportSchema(
            schemaVersion: 1,
            exportedAt: Date(),
            folders: folders,
            prompts: prompts
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(export)
    }

    func exportMarkdown() async throws -> String {
        let (folders, prompts) = try await dbWriter.read { db in
            let folders = try Folder
                .order(Folder.Columns.sortOrder.asc, Folder.Columns.name.asc)
                .fetchAll(db)
            let prompts = try Prompt
                .order(Prompt.Columns.name.asc)
                .fetchAll(db)
            return (folders, prompts)
        }

        let exported = ISO8601DateFormatter().string(from: Date())
        var markdown = L10n.text("# PromptShelf 提示词\n\n", "# PromptShelf Export\n\n")
        markdown += L10n.text("_导出于 \(exported)_\n\n", "_Exported on \(exported)_\n\n")

        let foldersByParent = Dictionary(grouping: folders, by: { $0.parentId })
        let promptsByFolder = Dictionary(grouping: prompts, by: { $0.folderId })

        func headingPrefix(level: Int) -> String {
            String(repeating: "#", count: max(1, min(6, level)))
        }

        func appendPrompts(_ prompts: [Prompt], headingLevel: Int) {
            for prompt in prompts {
                markdown += "\(headingPrefix(level: headingLevel)) \(prompt.name)\n\n"
                markdown += "```\n\(prompt.content)\n```\n\n"
            }
        }

        func appendFolder(_ folder: Folder, headingLevel: Int) {
            markdown += "\(headingPrefix(level: headingLevel)) \(folder.name)\n\n"

            if let folderPrompts = promptsByFolder[folder.id] {
                appendPrompts(folderPrompts, headingLevel: headingLevel + 1)
            }

            let children = foldersByParent[folder.id] ?? []
            for child in children {
                appendFolder(child, headingLevel: headingLevel + 1)
            }
        }

        for root in foldersByParent[nil] ?? [] {
            appendFolder(root, headingLevel: 2)
        }

        let uncategorized = promptsByFolder[nil] ?? []
        if !uncategorized.isEmpty {
            markdown += L10n.text("## 未分类\n\n", "## Unfiled\n\n")
            appendPrompts(uncategorized, headingLevel: 3)
        }

        return markdown
    }

    // MARK: - Import

    func importJSON(
        from data: Data,
        duplicateHandling: DuplicateHandling = .skip
    ) async throws -> (folders: Int, prompts: Int) {
        let schema = try Self.decodeExport(data)

        let (foldersImported, promptsImported) = try await dbWriter.write { db -> (Int, Int) in
            let existingFolders = try Folder.fetchAll(db)
            let orderedFolders = Self.orderFoldersForImport(
                schema.folders, existingIDs: Set(existingFolders.map(\.id))
            )
            var resultingFolders = existingFolders.reduce(into: [String: Folder]()) { $0[$1.id] = $1 }
            for folder in orderedFolders where duplicateHandling == .replace || resultingFolders[folder.id] == nil {
                resultingFolders[folder.id] = folder
            }
            try FolderHierarchy.validate(folders: resultingFolders)
            var folderCount = 0
            var promptCount = 0
            var knownFolderIds = Set(try Folder.select(Folder.Columns.id).asRequest(of: String.self).fetchAll(db))
            var knownPromptIds = Set(try Prompt.select(Prompt.Columns.id).asRequest(of: String.self).fetchAll(db))

            for var folder in orderedFolders {
                if let parentId = folder.parentId, !knownFolderIds.contains(parentId) {
                    folder.parentId = nil
                }

                let exists = knownFolderIds.contains(folder.id)
                if exists {
                    if duplicateHandling == .replace {
                        try folder.update(db)
                    }
                } else {
                    try folder.insert(db)
                    knownFolderIds.insert(folder.id)
                    folderCount += 1
                }
            }

            for var prompt in schema.prompts {
                if let folderId = prompt.folderId, !knownFolderIds.contains(folderId) {
                    prompt.folderId = nil
                }

                let exists = knownPromptIds.contains(prompt.id)
                if exists {
                    if duplicateHandling == .replace {
                        try prompt.update(db)
                    }
                } else {
                    try prompt.insert(db)
                    knownPromptIds.insert(prompt.id)
                    promptCount += 1
                }
            }

            try PromptPinOrdering.assignMissingRanks(in: db)
            return (folderCount, promptCount)
        }

        logger.info("Imported \(foldersImported) folders, \(promptsImported) prompts")
        return (foldersImported, promptsImported)
    }

    private static func decodeExport(_ data: Data) throws -> ExportSchema {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let schema = try decoder.decode(ExportSchema.self, from: data)
        guard schema.schemaVersion == 1 else {
            throw ImportError.unsupportedSchemaVersion(schema.schemaVersion)
        }

        return schema
    }

    func importPlainText(name: String, content: String) async throws {
        try await dbWriter.write { db in
            var prompt = Prompt(name: name, content: content)
            try prompt.insert(db)
        }
    }

    func importCSV(from data: Data) async throws -> Int {
        guard !data.isEmpty else { return 0 }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ImportError.csvInvalidUTF8
        }

        let records = try CSVDocumentParser.parse(text)
        guard let headerRecord = records.first else { return 0 }

        let header = headerRecord.enumerated().map { index, field in
            var value = field.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if index == 0, value.hasPrefix("\u{FEFF}") {
                value.removeFirst()
            }
            return value.lowercased()
        }
        guard let nameIndex = header.firstIndex(of: "name") else {
            throw ImportError.csvMissingRequiredHeader(name: "name", record: 1)
        }
        guard let contentIndex = header.firstIndex(of: "content") else {
            throw ImportError.csvMissingRequiredHeader(name: "content", record: 1)
        }
        let promptsToImport: [(name: String, content: String)] = try records
            .dropFirst()
            .enumerated()
            .map { offset, record in
                try validatedCSVValues(
                    record,
                    nameIndex: nameIndex,
                    contentIndex: contentIndex,
                    recordNumber: offset + 1
                )
            }

        return try await dbWriter.write { db in
            var imported = 0
            for row in promptsToImport {
                var prompt = Prompt(name: row.name, content: row.content)
                try prompt.insert(db)
                imported += 1
            }
            return imported
        }
    }

    private func validatedCSVValues(
        _ record: [CSVField],
        nameIndex: Int,
        contentIndex: Int,
        recordNumber: Int
    ) throws -> (name: String, content: String) {
        let requiredFieldCount = max(nameIndex, contentIndex) + 1
        guard record.count >= requiredFieldCount else {
            throw ImportError.csvShortRow(
                record: recordNumber,
                expected: requiredFieldCount,
                actual: record.count
            )
        }

        let name = record[nameIndex].importValue
        let content = record[contentIndex].importValue
        guard !name.isEmpty else {
            throw ImportError.csvEmptyRequiredValue(name: "name", record: recordNumber)
        }
        guard !content.isEmpty else {
            throw ImportError.csvEmptyRequiredValue(name: "content", record: recordNumber)
        }
        return (name: name, content: content)
    }

    private static func orderFoldersForImport(_ folders: [Folder], existingIDs: Set<String>) -> [Folder] {
        enum VisitState {
            case visiting
            case visited
        }

        var foldersById: [String: Folder] = [:]
        for folder in folders {
            foldersById[folder.id] = folder
        }

        for (id, var folder) in foldersById {
            if let parentId = folder.parentId,
               parentId == id || (foldersById[parentId] == nil && !existingIDs.contains(parentId)) {
                folder.parentId = nil
                foldersById[id] = folder
            }
        }

        var ordered: [Folder] = []
        var states: [String: VisitState] = [:]

        func visit(_ folderId: String) {
            guard var folder = foldersById[folderId] else { return }

            switch states[folderId] {
            case .visited:
                return
            case .visiting:
                folder.parentId = nil
                foldersById[folderId] = folder
                states[folderId] = .visited
                ordered.append(folder)
                return
            case nil:
                break
            }

            states[folderId] = .visiting
            if let parentId = folder.parentId {
                visit(parentId)
            }
            guard states[folderId] != .visited else { return }

            states[folderId] = .visited
            ordered.append(foldersById[folderId] ?? folder)
        }

        for folder in folders {
            visit(folder.id)
        }
        for folderId in foldersById.keys where states[folderId] == nil {
            visit(folderId)
        }

        return ordered
    }
}
