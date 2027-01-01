@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct StringBodyScanLeanTests {
    private let file = FileID(rawValue: 14)
    private let interner = StringInterner()

    @Test
    func simpleStringTokensUnchanged() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"hello\"")
        #expect(tokens == [
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 0, 1)),
            Token(kind: .stringSegment(interner.intern("hello")), range: lexerFixtureRange(file, 1, 6)),
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 6, 7)),
            Token(kind: .eof, range: lexerFixtureRange(file, 7, 7)),
        ])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func escapedQuoteDoesNotCloseString() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a\\\"b\"")
        #expect(tokens == [
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 0, 1)),
            Token(kind: .stringSegment(interner.intern("a\\\"b")), range: lexerFixtureRange(file, 1, 5)),
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 5, 6)),
            Token(kind: .eof, range: lexerFixtureRange(file, 6, 6)),
        ])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func newlineDiagnosticPreserved() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a\nb\"")
        #expect(diagnostics.diagnostics.count == 1)
        #expect(diagnostics.diagnostics.first?.code == "KSWIFTK-LEX-0004")
        #expect(diagnostics.diagnostics.first?.primaryRange == lexerFixtureRange(file, 2, 3))
        #expect(tokens.last?.kind == .eof)
    }

    @Test
    func unterminatedStringDiagnosticPreserved() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"abc")
        #expect(diagnostics.diagnostics.count == 1)
        #expect(diagnostics.diagnostics.first?.code == "KSWIFTK-LEX-0002")
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("abc")) })
    }

    @Test
    func invalidSimpleEscapeDiagnosticPreserved() throws {
        let (_, diagnostics) = lexInFixture(file, interner, "\"a\\xb\"")
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0003" })
    }

    @Test
    func validUnicodeEscapeScanned() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"\\u0041\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { if case .stringSegment = $0.kind { return true }; return false })
    }

    @Test
    func templateExpressionScanned() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a${x}b\"")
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
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a$x b\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .templateSimpleNameStart })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func dollarAloneIsContent() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a$\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("a$")) })
    }

    @Test
    func doubleDollarStartsTemplateOnSecond() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a$$b\"")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .stringSegment(interner.intern("a$")) })
        #expect(tokens.contains { $0.kind == .templateSimpleNameStart })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("b")) })
    }

    @Test
    func escapedBackslashThenQuoteCloses() throws {
        let (tokens, _) = lexInFixture(file, interner, "\"a\\\\\"")
        #expect(tokens == [
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 0, 1)),
            Token(kind: .stringSegment(interner.intern("a\\\\")), range: lexerFixtureRange(file, 1, 4)),
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 4, 5)),
            Token(kind: .eof, range: lexerFixtureRange(file, 5, 5)),
        ])
    }

    @Test(arguments: [
        ("", 0, 0, 0), ("alpha_123", 9, 1, 1), ("_", 1, 1, 1),
        ("$a", 0, 0, 0), ("1foo", 0, 0, 1), ("π2", 3, 2, 2),
        ("𐐀9", 5, 4, 4), ("e\u{301}2", 4, 1, 1), ("\u{301}x", 0, 0, 2),
        ("🧪a", 0, 0, 0),
    ])
    func typedTemplateIdentifierScanPreservesSlicedByteOffsets(value: String, name: Int, start: Int, continuation: Int) {
        var framed = Data([0xFF, 0xFE])
        framed.append(contentsOf: value.utf8)
        let bytes = framed[2...]
        #expect(LeanParser.templateIdentifierWidth(in: bytes, at: bytes.startIndex, mode: .name) == name)
        #expect(LeanParser.templateIdentifierWidth(in: bytes, at: bytes.startIndex, mode: .startScalar) == start)
        #expect(LeanParser.templateIdentifierWidth(in: bytes, at: bytes.startIndex, mode: .continuationScalar) == continuation)
        #expect(LeanParser.templateIdentifierWidth(in: bytes, at: bytes.startIndex - 1, mode: .name) == 0)
        #expect(LeanParser.templateIdentifierWidth(in: bytes, at: bytes.endIndex, mode: .name) == 0)
        let malformed = Data([0xFF, 0xC3])[1...]
        #expect(LeanParser.templateIdentifierWidth(in: malformed, at: malformed.startIndex, mode: .name) == 0)
    }

    @Test(arguments: [
        ("", ["7:0:0"]), ("a\"", ["0:0:1", "1:1:2"]),
        ("$π2!", ["6:0:4"]), ("\\u0041\"", ["2:0:6", "0:0:6", "1:6:7"]),
        ("\\u\"", ["3:0:2", "1:2:3"]),
    ])
    func typedStringBodyEventScanPreservesEmptyAndByteRanges(value: String, expected: [String]) throws {
        var framed = Data([0xFF])
        framed.append(contentsOf: value.utf8)
        let events = try #require(LeanParser.stringBodyScan(in: framed, at: 1))
        #expect(events.map { "\($0.type):\($0.start):\($0.end)" } == expected)
        #expect(LeanParser.stringBodyScan(in: framed, at: -1) == nil)
        #expect(LeanParser.stringBodyScan(in: framed, at: framed.count + 1) == nil)
        let empty = try #require(LeanParser.stringBodyScan(in: Data(), at: 0))
        #expect(empty.map { "\($0.type):\($0.start):\($0.end)" } == ["7:0:0"])
    }

    @Test
    func unicodeAndBacktickedTemplatesUseByteRanges() {
        let (tokens, diagnostics) = lexInFixture(file, interner, #""$π2 $𐐀 $`a b` $🧪 \$π ${x}""#)
        #expect(tokens == [
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 0, 1)),
            Token(kind: .templateSimpleNameStart, range: lexerFixtureRange(file, 1, 2)),
            Token(kind: .identifier(interner.intern("π2")), range: lexerFixtureRange(file, 2, 5)),
            Token(kind: .stringSegment(interner.intern(" ")), range: lexerFixtureRange(file, 5, 6)),
            Token(kind: .templateSimpleNameStart, range: lexerFixtureRange(file, 6, 7)),
            Token(kind: .identifier(interner.intern("𐐀")), range: lexerFixtureRange(file, 7, 11)),
            Token(kind: .stringSegment(interner.intern(" ")), range: lexerFixtureRange(file, 11, 12)),
            Token(kind: .templateSimpleNameStart, range: lexerFixtureRange(file, 12, 13)),
            Token(kind: .backtickedIdentifier(interner.intern("a b")), range: lexerFixtureRange(file, 13, 18)),
            Token(kind: .stringSegment(interner.intern(#" $🧪 \$π "#)), range: lexerFixtureRange(file, 18, 30)),
            Token(kind: .templateExprStart, range: lexerFixtureRange(file, 30, 32)),
            Token(kind: .identifier(interner.intern("x")), range: lexerFixtureRange(file, 32, 33)),
            Token(kind: .templateExprEnd, range: lexerFixtureRange(file, 33, 34)),
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 34, 35)),
            Token(kind: .eof, range: lexerFixtureRange(file, 35, 35)),
        ])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func unterminatedBacktickedTemplateConsumesThroughEOF() {
        let (tokens, diagnostics) = lexInFixture(file, interner, "\"a$`name\nb\"")
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0002", "KSWIFTK-LEX-0002"])
        #expect(diagnostics.diagnostics.map(\.primaryRange) == [lexerFixtureRange(file, 3, 11), lexerFixtureRange(file, 0, 11)])
        #expect(tokens == [
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 0, 1)),
            Token(kind: .stringSegment(interner.intern("a")), range: lexerFixtureRange(file, 1, 2)),
            Token(kind: .templateSimpleNameStart, range: lexerFixtureRange(file, 2, 3)),
            Token(kind: .backtickedIdentifier(interner.intern("name\nb\"")), range: lexerFixtureRange(file, 3, 11)),
            Token(kind: .eof, range: lexerFixtureRange(file, 11, 11)),
        ])
    }

    @Test
    func invalidUnicodeEscapeAndUnterminatedTemplateKeepDiagnosticRanges() {
        let (tokens, diagnostics) = lexInFixture(file, interner, #""\uXX00$π$`a"#)
        #expect(diagnostics.diagnostics.map(\.code) == [
            "KSWIFTK-LEX-0003", "KSWIFTK-LEX-0002", "KSWIFTK-LEX-0002",
        ])
        #expect(diagnostics.diagnostics.map(\.primaryRange) == [lexerFixtureRange(file, 1, 13), lexerFixtureRange(file, 11, 13), lexerFixtureRange(file, 0, 13)])
        #expect(tokens == [
            Token(kind: .stringQuote, range: lexerFixtureRange(file, 0, 1)),
            Token(kind: .templateSimpleNameStart, range: lexerFixtureRange(file, 7, 8)),
            Token(kind: .identifier(interner.intern("π")), range: lexerFixtureRange(file, 8, 10)),
            Token(kind: .templateSimpleNameStart, range: lexerFixtureRange(file, 10, 11)),
            Token(kind: .backtickedIdentifier(interner.intern("a")), range: lexerFixtureRange(file, 11, 13)),
            Token(kind: .eof, range: lexerFixtureRange(file, 13, 13)),
        ])
    }

}
