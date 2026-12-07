@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CharacterLiteralRecoveryTests {
    enum Problem: Sendable {
        case empty, extra, unterminated, incompleteEscape, invalidEscape, invalidUnicode, invalidUTF8, nonBMP

        var code: String {
            self == .unterminated || self == .incompleteEscape ? "KSWIFTK-LEX-0002" : "KSWIFTK-LEX-0003"
        }

        var message: String {
            switch self {
            case .empty: "Empty character literal."
            case .extra: "Character literal must contain exactly one character."
            case .unterminated: "Unterminated character literal."
            case .incompleteEscape, .invalidEscape: "Invalid escape sequence in character literal."
            case .invalidUnicode: "Invalid unicode escape in character literal."
            case .invalidUTF8: "Invalid UTF-8 sequence in character literal."
            case .nonBMP: "Character literal must contain exactly one UTF-16 code unit."
            }
        }
    }

    struct Example: Sendable {
        let literal: String
        let value: UInt32
        let separator: String
        let hasNextToken: Bool
        let problems: [(Problem, Range<Int>)]

        init(
            _ literal: String, _ value: UInt32, _ problems: [(Problem, Range<Int>)],
            separator: String = "", hasNextToken: Bool = false
        ) {
            self.literal = literal
            self.value = value
            self.separator = separator
            self.hasNextToken = hasNextToken
            self.problems = problems
        }
    }

    @Test(arguments: [
        Example("''", 0, [(.empty, 0 ..< 2)], hasNextToken: true),
        Example("'", 0, [(.unterminated, 0 ..< 1)]),
        Example("'", 0, [(.unterminated, 0 ..< 1)], separator: "\n", hasNextToken: true),
        Example("'a", 97, [(.unterminated, 0 ..< 2)]),
        Example("'a", 97, [(.unterminated, 0 ..< 2)], separator: "\n", hasNextToken: true),
        Example("'ab'", 97, [(.extra, 0 ..< 3)], hasNextToken: true),
        Example("'ab", 97, [(.extra, 0 ..< 3), (.unterminated, 0 ..< 3)]),
        Example("'abc", 97, [(.extra, 0 ..< 3), (.unterminated, 0 ..< 5)], separator: "\n", hasNextToken: true),
        Example("'abc", 97, [(.extra, 0 ..< 3), (.unterminated, 0 ..< 5)], separator: "\r", hasNextToken: true),
        Example("'abc", 97, [(.extra, 0 ..< 3), (.unterminated, 0 ..< 5)], separator: "\r\n", hasNextToken: true),
        Example(#"'\u3042x'"#, 0x3042, [(.extra, 0 ..< 8)], hasNextToken: true),
        Example("'あé'", 0x3042, [(.extra, 0 ..< 5)], hasNextToken: true),
        Example("'😀x'", 0, [(.nonBMP, 0 ..< 6)], hasNextToken: true),
        Example("'😀x", 0, [(.nonBMP, 0 ..< 6), (.unterminated, 0 ..< 7)], separator: "\r\n", hasNextToken: true),
        Example(#"'\uD800'"#, 0xD800, [], hasNextToken: true),
        Example(#"'\qxy"#, 0, [(.invalidEscape, 1 ..< 3), (.unterminated, 0 ..< 6)], separator: "\n", hasNextToken: true),
        Example(#"'\u12x'"#, 0, [(.invalidUnicode, 1 ..< 7)], hasNextToken: true),
        Example(#"'\'x'"#, 0x27, [(.extra, 0 ..< 4)], hasNextToken: true),
    ])
    func preservesTokenRangesTriviaAndDiagnostics(_ example: Example) {
        let source = example.literal + example.separator + (example.hasNextToken ? "+" : "")
        let result = lex(source)
        let end = source.utf8.count
        var tokens = [Token(kind: .charLiteral(example.value), range: range(0 ..< example.literal.utf8.count), leadingTrivia: [])]
        if example.hasNextToken {
            let trivia: [TriviaPiece] = example.separator.isEmpty ? [] : [.newline]
            tokens.append(Token(kind: .symbol(.plus), range: range((end - 1) ..< end), leadingTrivia: trivia))
        }
        tokens.append(Token(kind: .eof, range: range(end ..< end), leadingTrivia: []))

        #expect(result.tokens == tokens)
        #expect(result.diagnostics.diagnostics == example.problems.map { diagnostic($0.0, $0.1) })
    }

    @Test(arguments: ["'\n", "\n'", "\r'", ""])
    func longSurplusPreservesByteOffsets(_ suffix: String) {
        let leading = "  "
        let content = "'あ"
        let surplus = String(repeating: "é", count: 4096)
        let source = leading + content + surplus + suffix
        let start = leading.utf8.count
        let diagnostics = DiagnosticEngine()
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data(source.utf8), interner: StringInterner(), diagnostics: diagnostics
        )
        lexer.offset = start
        let token = lexer.scanCharLiteral(leadingTrivia: [.spaces(start)], start: start)
        let closed = suffix.hasPrefix("'")
        let cursor = start + content.utf8.count + surplus.utf8.count + (closed ? 1 : 0)
        let extra = start ..< (start + content.utf8.count + 1)
        var expected = [diagnostic(.extra, extra)]
        if !closed {
            expected.append(diagnostic(.unterminated, start ..< min(cursor + 1, source.utf8.count)))
        }

        #expect(token == Token(kind: .charLiteral(0x3042), range: range(start ..< cursor), leadingTrivia: [.spaces(start)]))
        #expect(lexer.offset == cursor)
        #expect(diagnostics.diagnostics == expected)
    }

    @Test
    func incompleteEscapeLeavesBackslashForTheNextScan() {
        let diagnostics = DiagnosticEngine()
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data([0x27, 0x5C]), interner: StringInterner(), diagnostics: diagnostics
        )

        #expect(lexer.scanCharLiteral(leadingTrivia: [], start: 0) ==
            Token(kind: .charLiteral(0), range: range(0 ..< 2), leadingTrivia: []))
        #expect(lexer.offset == 1)
        #expect(diagnostics.diagnostics == [diagnostic(.incompleteEscape, 0 ..< 2)])
    }

    @Test(arguments: [[UInt8(0xFF)], [0xED, 0xA0, 0x80], [0xF0, 0x9F]])
    func invalidUTF8ReportsContentBeforeUnterminated(_ malformed: [UInt8]) {
        let diagnostics = DiagnosticEngine()
        let source = Data([0x27] + malformed + [0x0A, 0x2B])
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: source, interner: StringInterner(), diagnostics: diagnostics
        )
        let stop = 1 + malformed.count

        #expect(lexer.lexAll() == [
            Token(kind: .charLiteral(0), range: range(0 ..< stop), leadingTrivia: []),
            Token(kind: .symbol(.plus), range: range((stop + 1) ..< (stop + 2)), leadingTrivia: [.newline]),
            Token(kind: .eof, range: range((stop + 2) ..< (stop + 2)), leadingTrivia: []),
        ])
        let unterminatedEnd = malformed.count == 1 ? stop : stop + 1
        #expect(diagnostics.diagnostics == [
            diagnostic(.invalidUTF8, 1 ..< 2), diagnostic(.unterminated, 0 ..< unterminatedEnd),
        ])
    }

    private func diagnostic(_ problem: Problem, _ offsets: Range<Int>) -> Diagnostic {
        Diagnostic(severity: .error, code: problem.code, message: problem.message, primaryRange: range(offsets), secondaryRanges: [])
    }

    @Test
    func scansOffsetsInBorrowedDataSlice() throws {
        let source = Data("zz'abc'x".utf8).dropFirst(2)
        let outcome = try #require(LeanParser.recoverCharacterLiteral(source, at: 2))
        #expect(outcome.end == 5)
        #expect(outcome.closed)
    }

    private func range(_ offsets: Range<Int>) -> SourceRange {
        let file = FileID(rawValue: 0)
        return SourceRange(
            start: SourceLocation(file: file, offset: offsets.lowerBound),
            end: SourceLocation(file: file, offset: offsets.upperBound)
        )
    }
}
