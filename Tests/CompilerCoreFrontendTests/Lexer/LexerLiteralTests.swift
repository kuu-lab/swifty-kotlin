@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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
        let outcome = try #require(LeanParser.scanCharacterLiteral(source, at: 0))
        #expect(outcome.tokenEnd == 5)
        #expect(outcome.cursor == 5)
        #expect(outcome.diagnostics.count == 1)
        #expect(outcome.diagnostics.first?.problem == .surplus)
        #expect(outcome.diagnostics.first?.start == 0)
        #expect(outcome.diagnostics.first?.end == 3)
    }

    private func range(_ offsets: Range<Int>) -> SourceRange {
        let file = FileID(rawValue: 0)
        return SourceRange(
            start: SourceLocation(file: file, offset: offsets.lowerBound),
            end: SourceLocation(file: file, offset: offsets.upperBound)
        )
    }
}

@Suite("Integer literal generated scan")
struct IntegerLiteralGeneratedTests {
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // "123" as int -> outcome 0, bits 123
        let oneTwoThree: [UInt8] = [0x31, 0x32, 0x33]
        let result = LeanParser.runScan(IntegerLiteralInput(bytes: oneTwoThree, kind: 0))
        #expect(result != nil)
        #expect(result?.outcome == 0)
        #expect(result?.bits == 123)
        // oversized magnitude -> invalidMagnitude or overflow outcome (not success)
        let hugeBytes: [UInt8] = Array("99999999999999999999999".utf8)
        let huge = LeanParser.runScan(IntegerLiteralInput(bytes: hugeBytes, kind: 0))
        #expect(huge != nil)
        #expect(huge?.outcome == 4 || huge?.outcome == 5)
    }
}

@Suite
struct NumericLiteralScanTests {
    struct Example: Sendable {
        let literal: String
        let expectation: @Sendable (String) -> TokenKind
        let problems: [(code: String, message: String, Range<Int>)]

        init(
            _ literal: String, _ expectation: @escaping @Sendable (String) -> TokenKind,
            _ problems: [(String, String, Range<Int>)] = []
        ) {
            self.literal = literal
            self.expectation = expectation
            self.problems = problems
        }
    }

    static let invalidNumber = "Invalid number format in numeric literal."

    @Test(arguments: [
        Example("42", { .intLiteral($0) }),
        Example("42L", { .longLiteral($0) }),
        Example("42l", { .longLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Use uppercase 'L' for Long suffix; lowercase 'l' is not allowed.", 2 ..< 3),
        ]),
        Example("42u", { .uintLiteral($0) }),
        Example("42U", { .uintLiteral($0) }),
        Example("42UL", { .ulongLiteral($0) }),
        Example("42uL", { .ulongLiteral($0) }),
        Example("42ul", { .ulongLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Use uppercase 'L' for ULong suffix; lowercase 'l' is not allowed.", 3 ..< 4),
        ]),
        Example("4.5", { .doubleLiteral($0) }),
        Example("4.5f", { .floatLiteral($0) }),
        Example("4.5F", { .floatLiteral($0) }),
        Example("1e5", { .doubleLiteral($0) }),
        Example("1e+5", { .doubleLiteral($0) }),
        Example("1e-5", { .doubleLiteral($0) }),
        Example("1E5", { .doubleLiteral($0) }),
        Example("0x1F", { .intLiteral($0) }),
        Example("0X1f", { .intLiteral($0) }),
        Example("0x1FL", { .longLiteral($0) }),
        Example("0b101", { .intLiteral($0) }),
        Example("0B101u", { .uintLiteral($0) }),
        Example("1_000_000", { .intLiteral($0) }),
        Example("0x1F_F", { .intLiteral($0) }),
        Example("007", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0005", "Leading zeros are not allowed in integer literals.", 0 ..< 3),
        ]),
        Example("0", { .intLiteral($0) }),
        Example("0o17", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Octal literal prefix '0o' is not supported in Kotlin.", 0 ..< 2),
        ]),
        Example("0O17", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Octal literal prefix '0o' is not supported in Kotlin.", 0 ..< 2),
        ]),
        Example("1_", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0006", "Trailing underscore in numeric literal.", 1 ..< 2),
        ]),
        Example("0x_1F", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0006", "Invalid underscore placement in numeric literal.", 2 ..< 3),
        ]),
        Example("0x1F_", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0006", "Trailing underscore in numeric literal.", 4 ..< 5),
        ]),
        Example("2.5u", { .uintLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Unsigned suffix 'u'/'U' is not allowed on floating-point literals.", 3 ..< 4),
        ]),
        Example("2.5L", { .longLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Long suffix 'L' is not allowed on floating-point literals.", 3 ..< 4),
        ]),
        Example("0b101f", { .floatLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Float suffix is not allowed on hex or binary literals.", 5 ..< 6),
        ]),
        Example("5d", { .doubleLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Double suffix 'd'/'D' is not supported in Kotlin.", 1 ..< 2),
        ]),
        Example("1e", { .doubleLiteral($0) }, [
            ("KSWIFTK-LEX-0003", invalidNumber, 0 ..< 3),
        ]),
        Example("0x", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0003", invalidNumber, 0 ..< 3),
        ]),
    ])
    func scansLiteralWithExactDiagnostics(_ example: Example) {
        let source = example.literal + " +"
        let result = lex(source)
        let literalEnd = example.literal.utf8.count
        let end = source.utf8.count
        let tokens = [
            Token(kind: example.expectation(example.literal), range: range(0 ..< literalEnd), leadingTrivia: []),
            Token(kind: .symbol(.plus), range: range((end - 1) ..< end), leadingTrivia: [.spaces(1)]),
            Token(kind: .eof, range: range(end ..< end), leadingTrivia: []),
        ]

        #expect(result.tokens == tokens)
        #expect(result.diagnostics.diagnostics == example.problems.map { code, message, offsets in
            Diagnostic(severity: .error, code: code, message: message, primaryRange: range(offsets), secondaryRanges: [])
        })
    }

    @Test
    func dotNotFollowedByDigitStopsLiteral() {
        let result = lex("4.x")
        let tokens = result.tokens
        #expect(tokens.count == 4)
        guard case let .intLiteral(text) = tokens[0].kind else {
            Issue.record("expected int literal, got \(tokens[0].kind)")
            return
        }
        #expect(text == "4")
        #expect(tokens[0].range == range(0 ..< 1))
    }

    @Test
    func leanBridgeScansLongLiteralFromByteOffset() throws {
        let digits = String(repeating: "9", count: 4096)
        let source = "1 " + digits + "L +"
        let start = 2
        let scan = try #require(LeanParser.scanNumericLiteral(Data(source.utf8), start: start, cursor: start))

        #expect(scan.endPos == start + digits.utf8.count + 1)
        #expect(scan.kind == 1)
        #expect(scan.diags.isEmpty)
    }

    @Test
    func leanBridgeReportsDiagnosticsInOrder() throws {
        let scan = try #require(LeanParser.scanNumericLiteral(Data("42ul".utf8), start: 0, cursor: 0))

        #expect(scan.endPos == 4)
        #expect(scan.kind == 2)
        #expect(scan.diags.count == 1)
        #expect(scan.diags.first?.variant == 3)
    }

    private func range(_ offsets: Range<Int>) -> SourceRange {
        let file = FileID(rawValue: 0)
        return SourceRange(
            start: SourceLocation(file: file, offset: offsets.lowerBound),
            end: SourceLocation(file: file, offset: offsets.upperBound)
        )
    }
}

@Suite
struct RawStringQuoteRunTests {
    @Test(arguments: [3, 4, 5, 6, 7, 8], ["", "$$", "$$$"])
    func closingRunPreservesContentAndRanges(quoteCount: Int, prefix: String) {
        let opening = prefix + String(repeating: "\"", count: 3)
        let content = "é \" and \"\" "
        let source = opening + content + String(repeating: "\"", count: quoteCount) + ";next"
        let result = lex(source)
        let quote: TokenKind = prefix.isEmpty ? .rawStringQuote : .multiDollarRawStringQuote(dollarCount: prefix.count)
        let closingStart = opening.utf8.count + content.utf8.count + quoteCount - 3

        #expect(result.diagnostics.diagnostics.isEmpty)
        #expect(result.tokens.map(\.kind) == [
            quote,
            .stringSegment(result.interner.intern(content + String(repeating: "\"", count: quoteCount - 3))),
            quote, .symbol(.semicolon), .identifier(result.interner.intern("next")), .eof,
        ])
        #expect(result.tokens[0].range.start.offset == 0)
        #expect(result.tokens[0].range.end.offset == opening.utf8.count)
        #expect(result.tokens[1].range.start.offset == opening.utf8.count)
        #expect(result.tokens[1].range.end.offset == closingStart)
        #expect(result.tokens[2].range.start.offset == closingStart)
        #expect(result.tokens[2].range.end.offset == closingStart + 3)
        #expect(result.tokens[3].range.start.offset == closingStart + 3)
    }

    @Test(arguments: [6, 7, 8], ["", "$$"])
    func allQuoteLiteral(quoteCount: Int, prefix: String) {
        let result = lex(prefix + String(repeating: "\"", count: quoteCount))
        let segments = result.tokens.compactMap { token -> String? in
            guard case let .stringSegment(value) = token.kind else { return nil }
            return result.interner.resolve(value)
        }
        #expect(result.diagnostics.diagnostics.isEmpty)
        #expect(segments == (quoteCount == 6 ? [] : [String(repeating: "\"", count: quoteCount - 6)]))
        #expect(result.tokens[result.tokens.count - 2].range.start.offset == prefix.count + quoteCount - 3)
        #expect(result.tokens.last?.range.start.offset == prefix.count + quoteCount)
    }

    @Test(arguments: ["", "$$", "$$$"])
    func templateBoundariesPreserveTrailingQuotes(prefix: String) {
        let dollars = prefix.isEmpty ? "$" : prefix
        let source = prefix + "\"\"\"a " + dollars + "name \"\" " + dollars + "{1}終\"\"\"\"\";"
        let result = lex(source)
        let quote: TokenKind = prefix.isEmpty ? .rawStringQuote : .multiDollarRawStringQuote(dollarCount: prefix.count)
        #expect(result.diagnostics.diagnostics.isEmpty)
        #expect(result.tokens.map(\.kind) == [
            quote, .stringSegment(result.interner.intern("a ")),
            .templateSimpleNameStart, .identifier(result.interner.intern("name")),
            .stringSegment(result.interner.intern(" \"\" ")),
            .templateExprStart, .intLiteral("1"), .templateExprEnd,
            .stringSegment(result.interner.intern("終\"\"")), quote, .symbol(.semicolon), .eof,
        ])
        let tail = result.tokens[result.tokens.count - 4]
        #expect(tail.range.end.offset == source.utf8.count - 4)
        #expect(tail.range.start.offset == source.utf8.count - 9)
    }

    @Test
    func threeQuotesRemainUnterminatedOpening() {
        let result = lex("\"\"\"")
        #expect(result.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0002"])
        #expect(result.tokens.map(\.kind) == [.rawStringQuote, .eof])
    }

    @Test(arguments: [0, 1, 2, 3, 4, 8, Int.max])
    func leanBridgeReturnsBodyLength(quoteCount: Int) {
        #expect(LeanParser.rawStringQuoteBodyLength(quoteCount) == (quoteCount < 3 ? quoteCount : quoteCount - 3))
    }

    @Test(arguments: ["", "$$", "$$$"], [0, 1, 2, 3, 4, 8])
    func quoteRunAtEOF(prefix: String, quoteCount: Int) {
        let dollars = prefix.isEmpty ? "$" : prefix
        let opening = prefix + "\"\"\""
        let source = opening + "é\" b\"\" " + dollars + "name " + dollars + "{1}abc"
            + String(repeating: "\"", count: quoteCount)
        let interner = StringInterner()
        let result = lex(source, interner: interner)

        let end = source.utf8.count
        if quoteCount < 3 {
            let diagnostic = result.diagnostics.diagnostics.first
            #expect(diagnostic?.code == "KSWIFTK-LEX-0002")
            #expect(diagnostic?.message == "Unterminated raw string literal.")
            #expect(diagnostic?.primaryRange?.start.offset == 0)
            #expect(diagnostic?.primaryRange?.end.offset == end)
            #expect(result.tokens.contains {
                $0.kind == .stringSegment(interner.intern("abc" + String(repeating: "\"", count: quoteCount)))
                    && $0.range.start.offset == end - quoteCount - 3 && $0.range.end.offset == end
            })
        } else {
            #expect(result.diagnostics.diagnostics.isEmpty)
            let closing = result.tokens.dropLast().last
            #expect(closing?.kind == (prefix.isEmpty ? .rawStringQuote : .multiDollarRawStringQuote(dollarCount: prefix.count)))
            #expect(closing?.range.start.offset == end - 3)
            #expect(closing?.range.end.offset == end)
        }
    }
}

@Suite
struct StringBodyScanLeanTests {
    private let file = FileID(rawValue: 14)
    private let interner = StringInterner()

    private func lex(_ source: String) -> ([Token], DiagnosticEngine) {
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: Data(source.utf8), interner: interner, diagnostics: diagnostics).lexAll()
        return (tokens, diagnostics)
    }

    private func range(_ start: Int, _ end: Int) -> SourceRange {
        SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
    }

    @Test
    func simpleStringTokensUnchanged() throws {
        let (tokens, diagnostics) = lex("\"hello\"")
        #expect(tokens == [
            Token(kind: .stringQuote, range: range(0, 1)),
            Token(kind: .stringSegment(interner.intern("hello")), range: range(1, 6)),
            Token(kind: .stringQuote, range: range(6, 7)),
            Token(kind: .eof, range: range(7, 7)),
        ])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func escapedQuoteDoesNotCloseString() throws {
        let (tokens, diagnostics) = lex("\"a\\\"b\"")
        #expect(tokens == [
            Token(kind: .stringQuote, range: range(0, 1)),
            Token(kind: .stringSegment(interner.intern("a\\\"b")), range: range(1, 5)),
            Token(kind: .stringQuote, range: range(5, 6)),
            Token(kind: .eof, range: range(6, 6)),
        ])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func newlineDiagnosticPreserved() throws {
        let (tokens, diagnostics) = lex("\"a\nb\"")
        #expect(diagnostics.diagnostics.count == 1)
        #expect(diagnostics.diagnostics.first?.code == "KSWIFTK-LEX-0004")
        #expect(diagnostics.diagnostics.first?.primaryRange == range(2, 3))
        #expect(tokens.last?.kind == .eof)
    }

    @Test
    func unterminatedStringDiagnosticPreserved() throws {
        let (tokens, diagnostics) = lex("\"abc")
        #expect(diagnostics.diagnostics.count == 1)
        #expect(diagnostics.diagnostics.first?.code == "KSWIFTK-LEX-0002")
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("abc")) })
    }

    @Test
    func invalidSimpleEscapeDiagnosticPreserved() throws {
        let (_, diagnostics) = lex("\"a\\xb\"")
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0003" })
    }

    @Test
    func validUnicodeEscapeScanned() throws {
        let (tokens, diagnostics) = lex("\"\\u0041\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { if case .stringSegment = $0.kind { return true }; return false })
    }

    @Test
    func templateExpressionScanned() throws {
        let (tokens, diagnostics) = lex("\"a${x}b\"")
        #expect(diagnostics.diagnostics.isEmpty)
        let templateStarts = tokens.filter { $0.kind == .templateExprStart }
        let templateEnds = tokens.filter { $0.kind == .templateExprEnd }
        #expect(templateStarts.count == 1)
        #expect(templateEnds.count == 1)
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("a")) })
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("b")) })
    }

    @Test
    func templateSimpleNameScanned() throws {
        let (tokens, diagnostics) = lex("\"a$x b\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .templateSimpleNameStart })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func dollarAloneIsContent() throws {
        let (tokens, diagnostics) = lex("\"a$\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("a$")) })
    }

    @Test
    func doubleDollarStartsTemplateOnSecond() throws {
        let (tokens, diagnostics) = lex("\"a$$b\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("a$")) })
        #expect(tokens.contains { $0.kind == .templateSimpleNameStart })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("b")) })
    }

    @Test
    func escapedBackslashThenQuoteCloses() throws {
        let (tokens, _) = lex("\"a\\\\\"")
        #expect(tokens == [
            Token(kind: .stringQuote, range: range(0, 1)),
            Token(kind: .stringSegment(interner.intern("a\\\\")), range: range(1, 4)),
            Token(kind: .stringQuote, range: range(4, 5)),
            Token(kind: .eof, range: range(5, 5)),
        ])
    }

    @Test
    func unicodeAndBacktickedTemplatesUseByteRanges() {
        let (tokens, diagnostics) = lex(#""$π2 $𐐀 $`a b` $🧪 \$π ${x}""#)
        #expect(tokens == [
            Token(kind: .stringQuote, range: range(0, 1)),
            Token(kind: .templateSimpleNameStart, range: range(1, 2)),
            Token(kind: .identifier(interner.intern("π2")), range: range(2, 5)),
            Token(kind: .stringSegment(interner.intern(" ")), range: range(5, 6)),
            Token(kind: .templateSimpleNameStart, range: range(6, 7)),
            Token(kind: .identifier(interner.intern("𐐀")), range: range(7, 11)),
            Token(kind: .stringSegment(interner.intern(" ")), range: range(11, 12)),
            Token(kind: .templateSimpleNameStart, range: range(12, 13)),
            Token(kind: .backtickedIdentifier(interner.intern("a b")), range: range(13, 18)),
            Token(kind: .stringSegment(interner.intern(#" $🧪 \$π "#)), range: range(18, 30)),
            Token(kind: .templateExprStart, range: range(30, 32)),
            Token(kind: .identifier(interner.intern("x")), range: range(32, 33)),
            Token(kind: .templateExprEnd, range: range(33, 34)),
            Token(kind: .stringQuote, range: range(34, 35)),
            Token(kind: .eof, range: range(35, 35)),
        ])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func unterminatedBacktickedTemplateConsumesThroughEOF() {
        let (tokens, diagnostics) = lex("\"a$`name\nb\"")
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0002", "KSWIFTK-LEX-0002"])
        #expect(diagnostics.diagnostics.map(\.primaryRange) == [range(3, 11), range(0, 11)])
        #expect(tokens == [
            Token(kind: .stringQuote, range: range(0, 1)),
            Token(kind: .stringSegment(interner.intern("a")), range: range(1, 2)),
            Token(kind: .templateSimpleNameStart, range: range(2, 3)),
            Token(kind: .backtickedIdentifier(interner.intern("name\nb\"")), range: range(3, 11)),
            Token(kind: .eof, range: range(11, 11)),
        ])
    }

    @Test
    func invalidUnicodeEscapeAndUnterminatedTemplateKeepDiagnosticRanges() {
        let (tokens, diagnostics) = lex(#""\uXX00$π$`a"#)
        #expect(diagnostics.diagnostics.map(\.code) == [
            "KSWIFTK-LEX-0003", "KSWIFTK-LEX-0002", "KSWIFTK-LEX-0002",
        ])
        #expect(diagnostics.diagnostics.map(\.primaryRange) == [range(1, 13), range(11, 13), range(0, 13)])
        #expect(tokens == [
            Token(kind: .stringQuote, range: range(0, 1)),
            Token(kind: .templateSimpleNameStart, range: range(7, 8)),
            Token(kind: .identifier(interner.intern("π")), range: range(8, 10)),
            Token(kind: .templateSimpleNameStart, range: range(10, 11)),
            Token(kind: .backtickedIdentifier(interner.intern("a")), range: range(11, 13)),
            Token(kind: .eof, range: range(13, 13)),
        ])
    }

    @Test
    func longStringTemplateScanResumesPastLongName() throws {
        let text = String(repeating: "a", count: 70_000)
        let name = "π" + text
        let body = text + "$" + name + "$`b c`\""
        let bytes = Data(body.utf8)
        let first = try #require(LeanParser.stringBodyScan(in: bytes, at: 0))
        #expect(first.map(\.type) == [0, 6])
        #expect(first.last?.start == text.utf8.count)
        #expect(first.last?.end == text.utf8.count + 1 + name.utf8.count)

        let (tokens, diagnostics) = lex("\"" + body)
        #expect(tokens.map(\.kind) == [
            .stringQuote, .stringSegment(interner.intern(text)),
            .templateSimpleNameStart, .identifier(interner.intern(name)),
            .templateSimpleNameStart, .backtickedIdentifier(interner.intern("b c")),
            .stringQuote, .eof,
        ])
        #expect(diagnostics.diagnostics.isEmpty)
    }
}
