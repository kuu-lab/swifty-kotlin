@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct MultiDollarStringLexerTests {
    @Test
    func generatedDollarScannerPreservesClassificationAndOffsets() throws {
        for (following, kind, literal, consumed) in [
            (UInt8(0), LeanParser.MultiDollarInterpolationKind.expression, 2, 5),
            (1, .simpleName, 2, 4),
            (2, .simpleName, 2, 4),
            (255, .literal, 4, 4),
        ] {
            let result = try #require(LeanParser.multiDollarInterpolation(
                requiredWidth: 2, consecutiveDollars: 4, followingByteKind: following
            ))
            #expect(result.kind == kind)
            #expect(result.literalDollars == literal)
            #expect(result.consumedLength == consumed)
        }
        #expect([(-1, 4), (2, -1), (1, Int.max)].allSatisfy { LeanParser.multiDollarInterpolation(requiredWidth: $0.0, consecutiveDollars: $0.1, followingByteKind: 0) == nil })
        #expect(LeanParser.multiDollarInterpolation(requiredWidth: 1, consecutiveDollars: Int.max - 1, followingByteKind: 0)?.consumedLength == Int.max)
    }

    @Test
    func regularMultiDollarStringsSupportEmptyAndSimpleNameTemplates() {
        let source = #"""
        val empty = $$""
        val two = $$"$$x"
        val four = $$$$"$$$$x"
        val eight = $$$$$$$$"$$$$$$$$x"
        """#
        let result = lex(source)

        #expect(!result.diagnostics.hasError)
        #expect(result.tokens.filter { $0.kind == .templateSimpleNameStart }.count == 3)
        #expect(result.tokens.compactMap { token -> String? in
            guard case let .identifier(name) = token.kind else { return nil }
            return result.interner.resolve(name)
        } == ["empty", "two", "x", "four", "x", "eight", "x"])
        #expect(result.tokens.compactMap { token -> Int? in
            guard case let .multiDollarStringQuote(dollarCount) = token.kind else { return nil }
            return dollarCount
        } == [2, 2, 2, 2, 4, 4, 8, 8])
    }
}

extension MultiDollarStringLexerTests {
    @Test
    func multiDollarEscapesKeepAcceptedBytesAndRecoveryRanges() throws {
        let body = #"\n\t\r\"\'\\\$\b\u0041"#
        let valid = lex("$$\"" + body + "\"")
        #expect(valid.diagnostics.diagnostics.isEmpty)
        #expect(valid.tokens.map(\.kind) == [
            .multiDollarStringQuote(dollarCount: 2),
            .stringSegment(valid.interner.intern(body)),
            .multiDollarStringQuote(dollarCount: 2),
            .eof,
        ])
        try #require(valid.tokens.count == 4)
        #expect(valid.tokens[1].range.start.offset == 3)
        #expect(valid.tokens[1].range.end.offset == 3 + body.utf8.count)

        let invalid = lex(#"$$"\q\uXX00tail""#)
        #expect(invalid.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003", "KSWIFTK-LEX-0003"])
        #expect(invalid.diagnostics.diagnostics.map { $0.primaryRange?.start.offset } == [3, 5])
        #expect(invalid.diagnostics.diagnostics.map { $0.primaryRange?.end.offset } == [5, 16])
        #expect(invalid.tokens.map(\.kind) == [
            .multiDollarStringQuote(dollarCount: 2),
            .stringSegment(invalid.interner.intern("tail")),
            .multiDollarStringQuote(dollarCount: 2),
            .eof,
        ])
        try #require(invalid.tokens.count == 4)
        #expect(invalid.tokens[1].range.start.offset == 11)
        #expect(invalid.tokens[1].range.end.offset == 15)

        let short = lex(#"$$"\uX""#)
        #expect(short.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(short.diagnostics.diagnostics.first?.primaryRange?.start.offset == 3)
        #expect(short.diagnostics.diagnostics.first?.primaryRange?.end.offset == 7)
        try #require(short.tokens.count == 4)
        #expect(short.tokens[1].kind == .stringSegment(short.interner.intern("X")))
        #expect(short.tokens[1].range.start.offset == 5)
        #expect(short.tokens[1].range.end.offset == 6)
    }

    @Test(arguments: [false, true])
    func underwidthAndNonStartingBytesRemainLiteral(raw: Bool) {
        let quote: TokenKind = raw ? .multiDollarRawStringQuote(dollarCount: 2) : .multiDollarStringQuote(dollarCount: 2)
        let openingLength = raw ? 5 : 3
        let sourceForBody: (String) -> String = { body in
            raw ? "$$\"\"\"\(body)\"\"\"" : "$$\"\(body)\""
        }

        for body in ["$name", "${1}", "$$-name"] {
            let result = lex(sourceForBody(body))
            #expect(result.tokens.map(\.kind) == [
                quote,
                .stringSegment(result.interner.intern(body)),
                quote,
                .eof,
            ])
            #expect(result.tokens[1].range.start.offset == openingLength)
            #expect(result.tokens[1].range.end.offset == openingLength + body.utf8.count)
            #expect(result.diagnostics.diagnostics.map(\.code).isEmpty)
        }
    }

    @Test(arguments: [false, true])
    func extraDollarsStayLiteralBeforeSimpleNameAndExpression(raw: Bool) {
        let quote: TokenKind = raw ? .multiDollarRawStringQuote(dollarCount: 2) : .multiDollarStringQuote(dollarCount: 2)
        let openingLength = raw ? 5 : 3
        let closingLength = raw ? 3 : 1
        let sourceForBody: (String) -> String = { body in
            raw ? "$$\"\"\"\(body)\"\"\"" : "$$\"\(body)\""
        }

        let simple = lex(sourceForBody("$$$$name"))
        #expect(simple.tokens.map(\.kind) == [
            quote,
            .stringSegment(simple.interner.intern("$$")),
            .templateSimpleNameStart,
            .identifier(simple.interner.intern("name")),
            quote,
            .eof,
        ])
        #expect(simple.tokens[1].range.start.offset == openingLength)
        #expect(simple.tokens[1].range.end.offset == openingLength + 2)
        #expect(simple.tokens[2].range.start.offset == openingLength + 2)
        #expect(simple.tokens[2].range.end.offset == openingLength + 4)
        #expect(simple.tokens[3].range.start.offset == openingLength + 4)
        #expect(simple.tokens[3].range.end.offset == openingLength + 8)
        #expect(simple.tokens[4].range.start.offset == openingLength + 8)
        #expect(simple.tokens[4].range.end.offset == openingLength + 8 + closingLength)
        #expect(simple.diagnostics.diagnostics.map(\.code).isEmpty)

        let unicode = lex(sourceForBody("$$変数"))
        #expect(unicode.tokens.map(\.kind) == [
            quote,
            .templateSimpleNameStart,
            .identifier(unicode.interner.intern("変数")),
            quote,
            .eof,
        ])
        #expect(unicode.tokens[1].range.start.offset == openingLength)
        #expect(unicode.tokens[1].range.end.offset == openingLength + 2)
        #expect(unicode.tokens[2].range.start.offset == openingLength + 2)
        #expect(unicode.tokens[2].range.end.offset == openingLength + 8)
        #expect(unicode.diagnostics.diagnostics.map(\.code).isEmpty)

        let backticked = lex(sourceForBody("$$`name`"))
        #expect(backticked.tokens.map(\.kind) == [
            quote,
            .templateSimpleNameStart,
            .backtickedIdentifier(backticked.interner.intern("name")),
            quote,
            .eof,
        ])
        #expect(backticked.tokens[1].range.start.offset == openingLength)
        #expect(backticked.tokens[1].range.end.offset == openingLength + 2)
        #expect(backticked.tokens[2].range.start.offset == openingLength + 2)
        #expect(backticked.tokens[2].range.end.offset == openingLength + 8)
        #expect(backticked.diagnostics.diagnostics.map(\.code).isEmpty)

        let expression = lex(sourceForBody("$$${1}"))
        #expect(expression.tokens.map(\.kind) == [
            quote,
            .stringSegment(expression.interner.intern("$")),
            .templateExprStart,
            .intLiteral("1"),
            .templateExprEnd,
            quote,
            .eof,
        ])
        #expect(expression.tokens[1].range.start.offset == openingLength)
        #expect(expression.tokens[1].range.end.offset == openingLength + 1)
        #expect(expression.tokens[2].range.start.offset == openingLength + 1)
        #expect(expression.tokens[2].range.end.offset == openingLength + 4)
        #expect(expression.tokens[3].range.start.offset == openingLength + 4)
        #expect(expression.tokens[3].range.end.offset == openingLength + 5)
        #expect(expression.tokens[4].range.start.offset == openingLength + 5)
        #expect(expression.tokens[4].range.end.offset == openingLength + 6)
        #expect(expression.tokens[5].range.start.offset == openingLength + 6)
        #expect(expression.tokens[5].range.end.offset == openingLength + 6 + closingLength)
        #expect(expression.diagnostics.diagnostics.map(\.code).isEmpty)
    }

    @Test(arguments: [false, true])
    func unterminatedMultiDollarStringsKeepTheirDiagnostic(raw: Bool) {
        let quote: TokenKind = raw ? .multiDollarRawStringQuote(dollarCount: 2) : .multiDollarStringQuote(dollarCount: 2)
        let bodies = raw ? ["$name", "x", "xy", "é", "😀", "abc\"", "abc\"\""] : ["$name"]
        for body in bodies {
            let source = raw ? "$$\"\"\"\(body)" : "$$\"\(body)"
            let result = lex(source)

            #expect(result.tokens.map(\.kind) == [quote, .stringSegment(result.interner.intern(body)), .eof])
            #expect(result.tokens.dropFirst().first?.range.start.offset == (raw ? 5 : 3))
            #expect(result.tokens.dropFirst().first?.range.end.offset == source.utf8.count)
            #expect(result.tokens.last?.range.start.offset == source.utf8.count)
            #expect(result.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0002"])
            #expect(result.diagnostics.diagnostics.first?.message ==
                (raw ? "Unterminated raw string literal." : "Unterminated string literal."))
            #expect(result.diagnostics.diagnostics.first?.primaryRange?.start.offset == 0)
            #expect(result.diagnostics.diagnostics.first?.primaryRange?.end.offset == source.utf8.count)
        }
    }
}

@Suite
struct TemplateIdentifierLeanTests {

    @Test(arguments: [false, true], [1, 2])
    func stringsKeepTheirTokenKindsAndByteRanges(raw: Bool, dollarCount: Int) {
        let quote = raw ? "\"\"\"" : "\""
        let marker = String(repeating: "$", count: dollarCount)
        let opener = (dollarCount > 1 ? marker : "") + quote
        let source = "\(opener)\(marker)0 \(marker)\u{0301} \(marker)_9é漢𐐀\u{0301}٣·😀\(marker)when\(marker)`x-y`\(quote)"
        let result = lex(source)
        let quoteKind: TokenKind = switch (raw, dollarCount > 1) {
        case (false, false): .stringQuote
        case (true, false): .rawStringQuote
        case (false, true): .multiDollarStringQuote(dollarCount: dollarCount)
        case (true, true): .multiDollarRawStringQuote(dollarCount: dollarCount)
        }

        let tokens: [(TokenKind, String)] = [
            (quoteKind, opener),
            (.stringSegment(result.interner.intern("\(marker)0 \(marker)\u{0301} ")), "\(marker)0 \(marker)\u{0301} "),
            (.templateSimpleNameStart, marker),
            (.identifier(result.interner.intern("_9é漢𐐀\u{0301}٣·")), "_9é漢𐐀\u{0301}٣·"),
            (.stringSegment(result.interner.intern("😀")), "😀"),
            (.templateSimpleNameStart, marker), (.identifier(result.interner.intern("when")), "when"),
            (.templateSimpleNameStart, marker), (.backtickedIdentifier(result.interner.intern("x-y")), "`x-y`"),
            (quoteKind, quote), (.eof, ""),
        ]
        var offset = 0
        let ranges = tokens.map { _, spelling in
            let start = offset
            offset += spelling.utf8.count
            return start ..< offset
        }
        #expect(result.tokens.map(\.kind) == tokens.map(\.0))
        #expect(result.tokens.map { $0.range.start.offset ..< $0.range.end.offset } == ranges)
        #expect(result.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func malformedUTF8PreservesTokenBoundariesAndDiagnostics() {
        let source = Data([0x22, 0x24, 0xF0, 0x90, 0x24, 0x61, 0xE2, 0x82, 0x0A])
        let file = FileID(rawValue: 0)
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: source, interner: interner, diagnostics: diagnostics).lexAll()

        #expect(tokens.map(\.kind) == [
            .stringQuote, .stringSegment(interner.intern("$�")), .templateSimpleNameStart,
            .identifier(interner.intern("a")), .stringSegment(interner.intern("�\n")), .eof,
        ])
        #expect(tokens.map { $0.range.start.offset ..< $0.range.end.offset } == [
            0 ..< 1, 1 ..< 4, 4 ..< 5, 5 ..< 6, 6 ..< 9, 9 ..< 9,
        ])
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0004", "KSWIFTK-LEX-0002"])
        #expect(diagnostics.diagnostics.compactMap { $0.primaryRange.map { $0.start.offset ..< $0.end.offset } }
            == [8 ..< 9, 0 ..< 9])
    }
}

@Suite
struct TemplateQuotedLiteralLeanTests {
    private let file = FileID(rawValue: 14)

    @Test(arguments: [
        "\"\"",
        #""é { \" }""#,
        #"'\''"#,
        "'}'",
        "\"\"\"\\\"\" é { }\\\"\"\"",
    ])
    func recoveryResumesAfterQuotedLiteral(literal: String) {
        let opening = "é "
        let beforeClose = opening + literal + " /* } */ { 0 } "
        let lexer = makeRecoveryLexer(beforeClose + "} next", start: opening.utf8.count)
        let result = lexer.scanTemplateExpression()

        let expectedClose = beforeClose.utf8.count
        #expect(result.tokens.isEmpty)
        #expect(result.closeRange == lexer.makeRange(start: expectedClose, end: expectedClose + 1))
        #expect(lexer.offset == expectedClose + 1)
        checkDepthDiagnostic(lexer, start: opening.utf8.count)
    }

    @Test(arguments: ["\"", "'}", "\"é } \\", "\"\"\"é }\"\""])
    func recoveryEndsAtEOFForUnclosedLiteral(literal: String) {
        let opening = "é "
        let source = opening + literal
        let lexer = makeRecoveryLexer(source, start: opening.utf8.count)
        let result = lexer.scanTemplateExpression()

        let end = source.utf8.count
        #expect(result.tokens.isEmpty)
        #expect(result.closeRange == lexer.makeRange(start: end, end: end))
        #expect(lexer.offset == end)
        checkDepthDiagnostic(lexer, start: opening.utf8.count)
    }

    @Test(arguments: [false, true], [false, true])
    func regularStringFinalEscapeDoesNotReplay(multiDollar: Bool, closed: Bool) {
        let opener = multiDollar ? "$$\"" : "\""
        let body = closed ? "é\\n" : "é\\"
        let source = opener + body + (closed ? "\"" : "")
        let lexer = makeRecoveryLexer(source, start: 0)
        let quote: TokenKind = multiDollar ? .multiDollarStringQuote(dollarCount: 2) : .stringQuote
        let tokens = lexer.lexAll()
        #expect(tokens.map(\.kind) == [quote, .stringSegment(lexer.interner.intern(body))] + (closed ? [quote, .eof] : [.eof]))
        #expect(tokens.dropFirst().first?.range == lexer.makeRange(start: opener.utf8.count, end: opener.utf8.count + body.utf8.count))
        #expect(lexer.offset == source.utf8.count)
        #expect(lexer.diagnostics.diagnostics.map(\.code) == (closed ? [] : ["KSWIFTK-LEX-0002", "KSWIFTK-LEX-0002"]))
        #expect(lexer.diagnostics.diagnostics.map(\.primaryRange) == (closed ? [] : [lexer.makeRange(start: source.utf8.count - 1, end: source.utf8.count), lexer.makeRange(start: 0, end: source.utf8.count)]))
    }

    private func makeRecoveryLexer(_ source: String, start: Int) -> KotlinLexer {
        let lexer = KotlinLexer(
            file: file, source: Data(source.utf8), interner: StringInterner(), diagnostics: DiagnosticEngine()
        )
        lexer.offset = start
        lexer.templateExpressionNestingDepth = Int.max
        return lexer
    }

    private func checkDepthDiagnostic(_ lexer: KotlinLexer, start: Int) {
        let diagnostics = lexer.diagnostics.diagnostics
        #expect(diagnostics.map(\.code) == ["KSWIFTK-LEX-0007"])
        #expect(diagnostics.first?.primaryRange == lexer.makeRange(start: start, end: start))
    }
}

@Suite
struct TemplateScanLeanTests {
    @Test
    func typedTemplateScanRetainsEventsAbsolutePositionsAndDepth() throws {
        let cases: [(String, UInt64, UInt64, Bool, Int, [[Int]])] = [
            ("", 0, 1, true, 0, [[4, 0, 0]]),
            ("}", 10, 1, true, 0, [[3, 10, 11]]),
            ("{}}", 0, 1, true, 0, [[1, 0, 1], [2, 1, 2], [3, 2, 3]]),
            ("// }\n}", 0, 1, true, 0, [[3, 5, 6]]),
            ("// }\r}", 0, 1, true, 0, [[3, 5, 6]]),
            ("// }\r\n}", 0, 1, true, 0, [[3, 6, 7]]),
            ("// }", 0, 1, true, 0, [[4, 4, 4]]),
            ("/* } */ }", 0, 1, true, 0, [[3, 8, 9]]),
            ("/* }", 0, 1, true, 0, [[4, 4, 4]]),
            ("\"}", 0, 1, false, 1, [[5, 0, 1]]),
            ("\"\"\"x", 0, 1, false, 1, [[6, 0, 3]]),
            ("'", 0, 1, false, 1, [[7, 0, 1]]),
            ("${", 0, 1, false, 1, [[8, 0, 2]]),
            ("{ \"", 0, 1, false, 2, [[1, 0, 1], [5, 2, 3]]),
            ("}}", 0, 2, true, 0, [[2, 0, 1], [3, 1, 2]]),
        ]
        for (source, pos, depth, terminal, depthAtStop, events) in cases {
            let result = try #require(LeanParser.templateScan(bytes: Array(source.utf8), pos: pos, depth: depth))
            #expect(result.terminal == terminal)
            #expect(result.depthAtStop == depthAtStop)
            #expect(result.events.map { [$0.type, $0.start, $0.end] } == events)
        }
    }

    private let file = FileID(rawValue: 15)
    private let interner = StringInterner()

    @Test
    func simpleTemplateExpression() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a${x}b\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .templateExprStart })
        #expect(tokens.contains { $0.kind == .templateExprEnd })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
        guard let exprEnd = tokens.first(where: { $0.kind == .templateExprEnd }) else {
            Issue.record("missing templateExprEnd")
            return
        }
        #expect(exprEnd.range == lexerFixtureRange(file, 5, 6))
    }

    @Test
    func braceInsideInnerStringDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ \"}\" }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        // The `}` inside the inner string is a string segment, not a brace token.
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("}")) })
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        guard let exprEnd = tokens.first(where: { $0.kind == .templateExprEnd }) else {
            Issue.record("missing templateExprEnd")
            return
        }
        #expect(exprEnd.range == lexerFixtureRange(file, 8, 9))
    }

    @Test
    func braceInsideCommentDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ /* } */ x }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
        guard let exprEnd = tokens.first(where: { $0.kind == .templateExprEnd }) else {
            Issue.record("missing templateExprEnd")
            return
        }
        #expect(exprEnd.range == lexerFixtureRange(file, 14, 15))
    }

    @Test(arguments: ["\n", "\r", "\r\n"], ["\"", "\"\"\""])
    func braceInsideLineCommentDoesNotCloseTemplate(newline: String, delimiter: String) throws {
        let prefix = delimiter + "${ // }" + newline + " x "
        let (tokens, diagnostics) = lexInFixture(file, interner, prefix + "}" + delimiter)
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
        let end = try #require(tokens.first { $0.kind == .templateExprEnd })
        #expect(end.range == lexerFixtureRange(file, prefix.utf8.count, prefix.utf8.count + 1))
    }

    @Test
    func braceInsideBacktickedIdentifierDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ `}` }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
        #expect(tokens.contains { $0.kind == .backtickedIdentifier(interner.intern("}")) })
    }

    @Test
    func braceInsideCharLiteralDoesNotCloseTemplate() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ '}' }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
    }

    @Test
    func nestedTemplateExpressionScans() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ \"${x}\" }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.filter { $0.kind == .templateExprStart }.count == 2)
        #expect(tokens.filter { $0.kind == .templateExprEnd }.count == 2)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func nestedBracesProduceBraceTokens() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ { } }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .symbol(.lBrace) })
        #expect(tokens.contains { $0.kind == .symbol(.rBrace) })
        guard let lbrace = tokens.first(where: { $0.kind == .symbol(.lBrace) }) else {
            Issue.record("missing lBrace")
            return
        }
        #expect(lbrace.range == lexerFixtureRange(file, 4, 5))
    }

    @Test
    func unterminatedTemplateExpressionDiagnostic() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ x")
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0002" })
    }

    @Test
    func rawStringInsideTemplate() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"${ \"\"\"}\"\"\" }\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(!tokens.contains { $0.kind == .symbol(.rBrace) })
    }

    @Test
    func unterminatedBlockCommentStopsAtEOF() throws {
        let (_, diagnostics) = lexInFixture(file, interner, "\"${ /* ")
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0002" })
    }
}

@testable import CompilerCore
import RuntimeABI
import Testing

struct KotlinStringSurrogateLiteralTests {
    @Test
    func escapedAndActualPrivateUseLiteralsRemainDistinctFromSurrogates() {
        let decoded = decodeKotlinStringEscapes(#"\uE000\uE7FF\uE800\uD800x\uDFFF\uD800\uDC00"#)
        #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(decoded) == [
            0xE000, 0xE7FF, 0xE800, 0xD800, 0x0078, 0xDFFF, 0xD800, 0xDC00,
        ])
        let actual = decodeKotlinStringEscapes("\u{E800}\u{E000}")
        #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(actual) == [0xE800, 0xE000])
    }
}
