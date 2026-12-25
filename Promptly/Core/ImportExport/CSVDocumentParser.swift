import Foundation

struct CSVField {
    let value: String
    let isQuoted: Bool

    var importValue: String {
        isQuoted ? value : value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum CSVDocumentParser {
    static func parse(_ text: String) throws -> [[CSVField]] {
        var parser = Parser(text: text)
        return try parser.parse()
    }

    private struct Parser {
        private enum State {
            case fieldStart
            case unquoted
            case quoted
            case afterQuote
        }

        private let text: String
        private var records: [[CSVField]] = []
        private var record: [CSVField] = []
        private var value = ""
        private var state = State.fieldStart
        private var index: String.Index
        private var recordStarted = false

        init(text: String) {
            self.text = text
            index = text.startIndex
        }

        mutating func parse() throws -> [[CSVField]] {
            while index < text.endIndex {
                let character = text[index]
                let nextIndex = text.index(after: index)
                try consume(character, nextIndex: nextIndex)
                advance(after: character, nextIndex: nextIndex)
            }
            try finishDocument()
            return records
        }

        private mutating func consume(_ character: Character, nextIndex: String.Index) throws {
            switch state {
            case .fieldStart:
                consumeAtFieldStart(character)
            case .unquoted:
                try consumeUnquoted(character)
            case .quoted:
                consumeQuoted(character, nextIndex: nextIndex)
            case .afterQuote:
                try consumeAfterQuote(character)
            }
        }

        private mutating func consumeAtFieldStart(_ character: Character) {
            if character == "\"" {
                state = .quoted
                recordStarted = true
            } else if character == "," {
                finishField(quoted: false)
                recordStarted = true
            } else if Self.isRecordEnding(character) {
                finishRecord(fieldWasQuoted: false)
            } else {
                value.append(character)
                state = .unquoted
                recordStarted = true
            }
        }

        private mutating func consumeUnquoted(_ character: Character) throws {
            if character == "\"" {
                throw malformedError
            } else if character == "," {
                finishField(quoted: false)
                state = .fieldStart
            } else if Self.isRecordEnding(character) {
                finishRecord(fieldWasQuoted: false)
            } else {
                value.append(character)
            }
        }

        private mutating func consumeQuoted(_ character: Character, nextIndex: String.Index) {
            guard character == "\"" else {
                value.append(character)
                return
            }

            if nextIndex < text.endIndex, text[nextIndex] == "\"" {
                value.append("\"")
                index = nextIndex
            } else {
                state = .afterQuote
            }
        }

        private mutating func consumeAfterQuote(_ character: Character) throws {
            if character == "," {
                finishField(quoted: true)
                state = .fieldStart
            } else if Self.isRecordEnding(character) {
                finishRecord(fieldWasQuoted: true)
            } else {
                throw malformedError
            }
        }

        private mutating func advance(after character: Character, nextIndex: String.Index) {
            if character == "\r", state == .fieldStart,
               nextIndex < text.endIndex, text[nextIndex] == "\n" {
                index = nextIndex
            }
            index = text.index(after: index)
        }

        private mutating func finishDocument() throws {
            switch state {
            case .quoted:
                throw malformedError
            case .afterQuote:
                finishRecord(fieldWasQuoted: true)
            case .unquoted:
                finishRecord(fieldWasQuoted: false)
            case .fieldStart where recordStarted || !record.isEmpty:
                finishRecord(fieldWasQuoted: false)
            case .fieldStart:
                break
            }
        }

        private mutating func finishField(quoted: Bool) {
            record.append(CSVField(value: value, isQuoted: quoted))
            value = ""
        }

        private mutating func finishRecord(fieldWasQuoted: Bool) {
            finishField(quoted: fieldWasQuoted)
            records.append(record)
            record = []
            recordStarted = false
            state = .fieldStart
        }

        private var malformedError: ImportExportService.ImportError {
            .csvMalformed(record: max(1, records.count))
        }

        private static func isRecordEnding(_ character: Character) -> Bool {
            // Swift treats a CRLF pair as one extended grapheme cluster.
            character == "\n" || character == "\r" || character == "\r\n"
        }
    }
}
