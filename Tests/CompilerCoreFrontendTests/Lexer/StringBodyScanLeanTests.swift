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
    func malformedBacktickedTemplateResumesAtLineBreak() {
        let (tokens, diagnostics) = lex("\"a$`name\nb\"")
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0002", "KSWIFTK-LEX-0004"])
        #expect(diagnostics.diagnostics.map(\.primaryRange) == [range(3, 8), range(8, 9)])
        #expect(tokens == [
            Token(kind: .stringQuote, range: range(0, 1)),
            Token(kind: .stringSegment(interner.intern("a")), range: range(1, 2)),
            Token(kind: .templateSimpleNameStart, range: range(2, 3)),
            Token(kind: .backtickedIdentifier(interner.intern("name")), range: range(3, 8)),
            Token(kind: .stringSegment(interner.intern("\nb")), range: range(8, 10)),
            Token(kind: .stringQuote, range: range(10, 11)),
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
