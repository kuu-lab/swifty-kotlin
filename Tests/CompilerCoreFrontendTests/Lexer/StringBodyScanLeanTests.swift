@testable import CompilerCore
import Foundation
import Testing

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

    private func kinds(_ tokens: [Token]) -> [String] {
        tokens.map { "\($0.kind)" }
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
}
