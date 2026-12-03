#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension MultiDollarStringLexerTests {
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
        let body = "$name"
        let source = raw ? "$$\"\"\"\(body)" : "$$\"\(body)"
        let result = lex(source)

        #expect(result.tokens.first?.kind == quote)
        #expect(result.tokens.last?.kind == .eof)
        #expect(result.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0002"])
        #expect(result.diagnostics.diagnostics.first?.message ==
            (raw ? "Unterminated raw string literal." : "Unterminated string literal."))
        #expect(result.diagnostics.diagnostics.first?.primaryRange?.start.offset == 0)
        #expect(result.diagnostics.diagnostics.first?.primaryRange?.end.offset == source.utf8.count)
    }
}
#endif
