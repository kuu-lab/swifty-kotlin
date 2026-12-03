@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CharacterLiteralRecoveryTests {
    enum Problem: Sendable {
        case empty, extra, unterminated, invalidUnicode, nonBMP

        var code: String { self == .unterminated ? "KSWIFTK-LEX-0002" : "KSWIFTK-LEX-0003" }

        var message: String {
            switch self {
            case .empty: "Empty character literal."
            case .extra: "Character literal must contain exactly one character."
            case .unterminated: "Unterminated character literal."
            case .invalidUnicode: "Invalid unicode escape in character literal."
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
        #expect(result.diagnostics.diagnostics == example.problems.map { problem, offsets in
            Diagnostic(severity: .error, code: problem.code, message: problem.message, primaryRange: range(offsets), secondaryRanges: [])
        })
    }

    @Test(arguments: ["'\n", "\n'", "\r'", ""])
    func leanBridgeScansLongSurplusFromByteOffset(_ suffix: String) throws {
        let prefix = "'あ"
        let surplus = String(repeating: "é", count: 4096)
        let start = prefix.utf8.count
        let closed = suffix.hasPrefix("'")
        let result = try #require(LeanParser.recoverCharacterLiteral(Data((prefix + surplus + suffix).utf8), at: start))

        #expect(result.end == start + surplus.utf8.count + (closed ? 1 : 0))
        #expect(result.closed == closed)
    }

    private func range(_ offsets: Range<Int>) -> SourceRange {
        let file = FileID(rawValue: 0)
        return SourceRange(
            start: SourceLocation(file: file, offset: offsets.lowerBound),
            end: SourceLocation(file: file, offset: offsets.upperBound)
        )
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(CharacterLiteralRecoveryInput(bytes: [0x61, 0x62, 0x27, 0x63]))
        #expect(result != nil)
        #expect(result?.consumed == 3)
        #expect(result?.closed == 1)
        let unclosed = LeanParser.runScan(CharacterLiteralRecoveryInput(bytes: [0x61, 0x0A, 0x27]))
        #expect(unclosed?.consumed == 1)
        #expect(unclosed?.closed == 0)
    }

}
