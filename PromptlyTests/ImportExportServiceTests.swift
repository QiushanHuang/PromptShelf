import XCTest
import GRDB
@testable import Promptly

@MainActor
final class ImportExportServiceTests: XCTestCase {
    private var db: DatabaseQueue?
    private var service: ImportExportService?
    private var promptRepo: PromptRepository?
    private var folderRepo: FolderRepository?

    private var sut: ImportExportService {
        get throws { try XCTUnwrap(service) }
    }

    private var promptRepository: PromptRepository {
        get throws { try XCTUnwrap(promptRepo) }
    }

    private var folderRepository: FolderRepository {
        get throws { try XCTUnwrap(folderRepo) }
    }

    override func setUp() async throws {
        let db = try TestDatabaseHelper.makeTestDatabase()
        self.db = db
        service = ImportExportService(dbWriter: db)
        promptRepo = PromptRepository(dbWriter: db)
        folderRepo = FolderRepository(dbWriter: db)
    }

    override func tearDown() async throws {
        db = nil
        service = nil
        promptRepo = nil
        folderRepo = nil
    }

    func test_exportJSON_withData_containsFoldersAndPrompts() async throws {
        let folder = try await folderRepository.create(name: "Work")
        _ = try await promptRepository.create(name: "Prompt A", content: "A", folderId: folder.id)
        _ = try await promptRepository.create(name: "Prompt B", content: "B")

        let data = try await sut.exportJSON()

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ImportExportService.ExportSchema.self, from: data)

        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.folders.count, 1)
        XCTAssertEqual(decoded.prompts.count, 2)
    }

    func test_exportMarkdown_withNestedFolders_producesExpectedHeadings() async throws {
        let root = try await folderRepository.create(name: "Root")
        let child = try await folderRepository.create(name: "Child", parentId: root.id)
        _ = try await promptRepository.create(name: "In Root", content: "Root content", folderId: root.id)
        _ = try await promptRepository.create(name: "In Child", content: "Child content", folderId: child.id)
        _ = try await promptRepository.create(name: "Loose", content: "Loose content")

        let markdown = try await sut.exportMarkdown()

        XCTAssertTrue(markdown.contains(L10n.isEnglish ? "# PromptShelf Export" : "# PromptShelf 提示词"))
        XCTAssertTrue(markdown.contains("## Root"))
        XCTAssertTrue(markdown.contains("### In Root"))
        XCTAssertTrue(markdown.contains("### Child"))
        XCTAssertTrue(markdown.contains("#### In Child"))
        XCTAssertTrue(markdown.contains(L10n.isEnglish ? "## Unfiled" : "## 未分类"))
        XCTAssertTrue(markdown.contains("```\nRoot content\n```"))
        XCTAssertTrue(markdown.contains("```\nChild content\n```"))
    }

    func test_importPlainText_withValidInput_insertsPrompt() async throws {
        try await sut.importPlainText(name: "Imported", content: "Body")

        let all = try await promptRepository.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.name, "Imported")
        XCTAssertEqual(all.first?.content, "Body")
    }

    func test_importCSV_withEmptyFile_returnsZero() async throws {
        let count = try await sut.importCSV(from: Data())
        XCTAssertEqual(count, 0)
    }

    func test_importCSV_withMissingHeaders_throwsTypedError() async throws {
        let csv = "title,body\nA,B\n"

        await assertCSVError(csv, equals: .csvMissingRequiredHeader(name: "name", record: 1))
    }

    func test_importCSV_withQuotedFields_parsesCorrectly() async throws {
        let csv = "name,content\n\"Hello, World\",\"Line 1, Line 2\"\n"
        let count = try await sut.importCSV(from: Data(csv.utf8))

        XCTAssertEqual(count, 1)

        let all = try await promptRepository.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.name, "Hello, World")
        XCTAssertEqual(all.first?.content, "Line 1, Line 2")
    }

    func test_importCSV_withEscapedQuotes_parsesCorrectly() async throws {
        let csv = "name,content\n\"He said \"\"Hi\"\"\",\"Quote: \"\"A\"\"\"\n"
        let count = try await sut.importCSV(from: Data(csv.utf8))

        XCTAssertEqual(count, 1)

        let all = try await promptRepository.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.name, "He said \"Hi\"")
        XCTAssertEqual(all.first?.content, "Quote: \"A\"")
    }

    func test_importCSV_withUTF8AndCRLF_parsesAllRecords() async throws {
        let csv = "content,name,ignored\r\n\"こんにちは 🌍\",\"Café\",x\r\nBody,Second,y\r\n"

        let count = try await sut.importCSV(from: Data(csv.utf8))
        XCTAssertEqual(count, 2)

        let all = try await promptRepository.fetchAll()
        XCTAssertEqual(Set(all.map(\.name)), ["Café", "Second"])
        XCTAssertEqual(all.first(where: { $0.name == "Café" })?.content, "こんにちは 🌍")
    }

    func test_importCSV_withUTF8ByteOrderMark_recognizesFirstHeader() async throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(contentsOf: "name,content\nPrompt,Body\n".utf8)

        let count = try await sut.importCSV(from: data)
        XCTAssertEqual(count, 1)
    }

    func test_importCSV_withEmbeddedNewlineAndTrailingEmptyField_preservesValues() async throws {
        let csv = "name,content,notes\n\"Multiline\",\"Line 1\nLine 2\",\n"

        let count = try await sut.importCSV(from: Data(csv.utf8))
        let prompts = try await promptRepository.fetchAll()
        XCTAssertEqual(count, 1)
        XCTAssertEqual(prompts.first?.content, "Line 1\nLine 2")
    }

    func test_importCSV_withEmbeddedCRLF_preservesRecordEndingExactly() async throws {
        let csv = "name,content\r\nPrompt,\"Line 1\r\nLine 2\"\r\n"

        let count = try await sut.importCSV(from: Data(csv.utf8))
        let prompts = try await promptRepository.fetchAll()
        XCTAssertEqual(count, 1)
        XCTAssertEqual(prompts.first?.content, "Line 1\r\nLine 2")
    }

    func test_importCSV_whenUnknownTrailingColumnIsOmitted_importsRequiredValues() async throws {
        let csv = "name,content,ignored\nPrompt,Body\n"

        let count = try await sut.importCSV(from: Data(csv.utf8))
        let prompts = try await promptRepository.fetchAll()

        XCTAssertEqual(count, 1)
        XCTAssertEqual(prompts.first?.name, "Prompt")
    }

    func test_importCSV_withQuotedWhitespace_preservesWhitespaceExactly() async throws {
        let csv = "name,content\n\"  Name  \",\"  body  \n\"\n"

        let count = try await sut.importCSV(from: Data(csv.utf8))
        XCTAssertEqual(count, 1)
        let prompt = try await promptRepository.fetchAll().first
        XCTAssertEqual(prompt?.name, "  Name  ")
        XCTAssertEqual(prompt?.content, "  body  \n")
    }

    func test_importCSV_withUnclosedQuote_throwsRecordNumber() async {
        await assertCSVError(
            "name,content\nGood,Body\nBroken,\"unterminated",
            equals: .csvMalformed(record: 2)
        )
    }

    func test_importCSV_withQuoteInsideUnquotedField_throwsRecordNumber() async {
        await assertCSVError(
            "name,content\nBad\"Name,Body\n",
            equals: .csvMalformed(record: 1)
        )
    }

    func test_importCSV_withCharactersAfterClosingQuote_throwsRecordNumber() async {
        await assertCSVError(
            "name,content\n\"Bad\"suffix,Body\n",
            equals: .csvMalformed(record: 1)
        )
    }

    func test_importCSV_withShortRow_throwsRecordNumber() async {
        await assertCSVError(
            "name,extra,content\nGood,x,Body\nShort,x\n",
            equals: .csvShortRow(record: 2, expected: 3, actual: 2)
        )
    }

    func test_importCSV_withEmptyRequiredValue_throwsFieldAndRecord() async {
        await assertCSVError(
            "name,content\nGood,Body\n,Missing name\n",
            equals: .csvEmptyRequiredValue(name: "name", record: 2)
        )
    }

    func test_importCSV_withEmptyRequiredContent_throwsFieldAndRecord() async {
        await assertCSVError(
            "name,content\nGood,\n",
            equals: .csvEmptyRequiredValue(name: "content", record: 1)
        )
    }

    func test_importCSV_withInvalidUTF8_throwsTypedError() async {
        do {
            _ = try await sut.importCSV(from: Data([0xFF]))
            XCTFail("Expected invalid UTF-8 error")
        } catch let error as ImportExportService.ImportError {
            XCTAssertEqual(error, .csvInvalidUTF8)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_importCSV_whenLaterRecordIsInvalid_insertsNothing() async throws {
        let csv = "name,content\nWould Import,Body\nBroken,\"unterminated"

        await assertCSVError(csv, equals: .csvMalformed(record: 2))
        let prompts = try await promptRepository.fetchAll()
        XCTAssertTrue(prompts.isEmpty)
    }

    func test_importJSON_missingFolderReference_importsPromptAsUncategorized() async throws {
        let missingFolderId = UUID().uuidString
        let prompt = Prompt(name: "Imported", content: "Text", folderId: missingFolderId)
        let schema = try makeSchema(folders: [], prompts: [prompt])

        let result = try await sut.importJSON(from: schema, duplicateHandling: .skip)
        XCTAssertEqual(result.folders, 0)
        XCTAssertEqual(result.prompts, 1)

        let fetched = try await promptRepository.fetch(id: prompt.id)
        XCTAssertNil(fetched?.folderId)
    }

    func test_importJSON_cyclicFolders_importsWithoutFailure() async throws {
        let folderAId = UUID().uuidString
        let folderBId = UUID().uuidString
        let folderA = Folder(id: folderAId, name: "A", parentId: folderBId)
        let folderB = Folder(id: folderBId, name: "B", parentId: folderAId)
        let schema = try makeSchema(folders: [folderA, folderB], prompts: [])

        let result = try await sut.importJSON(from: schema, duplicateHandling: .skip)
        XCTAssertEqual(result.folders, 2)

        let folders = try await folderRepository.fetchAll()
        XCTAssertEqual(folders.count, 2)
        XCTAssertTrue(folders.contains(where: { $0.parentId == nil }))
    }

    func test_importJSON_withReplaceMode_updatesExistingRecords() async throws {
        let existingFolder = Folder(id: "folder-1", name: "Old Folder")
        let existingPrompt = Prompt(id: "prompt-1", name: "Old", content: "Old Content", folderId: existingFolder.id)

        let db = try XCTUnwrap(db)
        try await db.write { db in
            var folder = existingFolder
            var prompt = existingPrompt
            try folder.insert(db)
            try prompt.insert(db)
        }

        let incomingFolder = Folder(id: existingFolder.id, name: "New Folder")
        let incomingPrompt = Prompt(id: existingPrompt.id, name: "New", content: "New Content", folderId: existingFolder.id)
        let schema = try makeSchema(folders: [incomingFolder], prompts: [incomingPrompt])

        let result = try await sut.importJSON(from: schema, duplicateHandling: .replace)
        XCTAssertEqual(result.folders, 0)
        XCTAssertEqual(result.prompts, 0)

        let updatedFolder = try await folderRepository.fetch(id: existingFolder.id)
        let updatedPrompt = try await promptRepository.fetch(id: existingPrompt.id)
        XCTAssertEqual(updatedFolder?.name, "New Folder")
        XCTAssertEqual(updatedPrompt?.name, "New")
        XCTAssertEqual(updatedPrompt?.content, "New Content")
    }

    func test_importJSON_unsupportedVersion_throwsError() async throws {
        let schema = ImportExportService.ExportSchema(
            schemaVersion: 999,
            exportedAt: Date(),
            folders: [],
            prompts: []
        )
        let data = try encode(schema)

        do {
            _ = try await sut.importJSON(from: data)
            XCTFail("Expected unsupported schema version error")
        } catch let error as ImportExportService.ImportError {
            switch error {
            case let .unsupportedSchemaVersion(version):
                XCTAssertEqual(version, 999)
            default:
                XCTFail("Unexpected import error: \(error)")
            }
        }
    }

    private func makeSchema(folders: [Folder], prompts: [Prompt]) throws -> Data {
        let schema = ImportExportService.ExportSchema(
            schemaVersion: 1,
            exportedAt: Date(),
            folders: folders,
            prompts: prompts
        )
        return try encode(schema)
    }

    private func encode(_ schema: ImportExportService.ExportSchema) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(schema)
    }

    private func assertCSVError(
        _ csv: String,
        equals expected: ImportExportService.ImportError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await sut.importCSV(from: Data(csv.utf8))
            XCTFail("Expected CSV import error", file: file, line: line)
        } catch let error as ImportExportService.ImportError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }
}
