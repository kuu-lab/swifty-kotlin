@testable import CompilerCore
import Foundation
import Testing

@Suite
struct LexerTriviaLeanParityTests {
    @Test(arguments: [
        "", " ", "\t ", "\r", "\n", "\r\n", "#", "#!", "/", "/=", "//", "/*", "/**/",
        "#!/usr/bin/env kotlin\r\nval x = 1", "#!a\rb\nname", " #!late\n/name",
        "// CR stays here\r\nnext", "// first\rstill a comment", "// /* still line trivia\nnext",
        "\rfirst\nsecond\r\nthird\r\r\nfourth", "\t\t \t  name",
        " /* outer /* inner */ tail *//**/next", "first \r\n/* outer /* inner */",
        "\"${  /* block */ 1 // comment\r\n + 2 }\"", " \t // 日本語\r\nβ | /",
        "first // trailing trivia", "first /*/", "first\u{0000}third",
    ])
    func matchesSwiftTriviaScanner(source: String) throws {
        try requireLeanScanner()
        expectParity(Data(source.utf8))
    }

    @Test
    func matchesSwiftForLongTriviaRuns() throws {
        try requireLeanScanner()
        let source = String(repeating: " \t\r\n", count: 1_024)
            + String(repeating: " ", count: 16_384)
            + "//" + String(repeating: "a", count: 16_384) + "\nlast"
        expectParity(Data(source.utf8))
    }

    @Test
    func preservesInvalidUTF8InTheSameRanges() throws {
        try requireLeanScanner()
        expectParity(Data([0x23, 0x21, 0xFF, 0x0A, 0x2F, 0x2F, 0x80, 0x0D, 0x0A, 0x2F, 0x2A, 0xFE]))
    }

    @Test
    func handsOffNestedCommentAtTheOpeningDelimiter() throws {
        let source = Data("/* outer /* inner */ tail */x".utf8)
        let handoff = try #require(LeanParser.scanTrivia(source, at: 0))
        #expect(handoff.kind == .blockComment)
        #expect(handoff.end == 0)
    }

    @Test
    func retainsCommentLineFeedsAndTheFirstToken() throws {
        try requireLeanScanner()
        let prefix = "#!script\r\n \t\t //日本語\r\n/* outer /* nested */ tail */\r"
        let output = lex(Data((prefix + "name").utf8), useLean: true)
        let token = try #require(output.tokens.first)
        #expect(token.leadingTrivia == [
            .shebang("#!script\r"), .newline, .spaces(1), .tabs(2), .spaces(1),
            .lineComment("//日本語\r"), .newline, .blockComment("/* outer /* nested */ tail */"), .newline,
        ])
        #expect(token.range.start.offset == prefix.utf8.count)
        #expect(token.range.end.offset == prefix.utf8.count + 4)
        #expect(output.names == ["name"])
        #expect(output.diagnostics.isEmpty)
    }

    @Test
    func usesOffsetsRelativeToTheBorrowedBuffer() throws {
        let source = Data("prefix#!script\r\n/".utf8).dropFirst(6)
        let shebang = try #require(LeanParser.scanTrivia(source, at: 0))
        #expect(shebang.kind == .shebang)
        #expect(shebang.end == 9)
        let slash = try #require(LeanParser.scanTrivia(source, at: source.count - 1))
        #expect(slash.kind == .stop)
        #expect(slash.end == source.count - 1)
    }

    @Test
    func stopsAtEndOfInput() throws {
        for source in [Data(), Data([0x2F])] {
            let stop = try #require(LeanParser.scanTrivia(source, at: source.count))
            #expect(stop.kind == .stop)
            #expect(stop.end == source.count)
            #expect(LeanParser.scanTrivia(source, at: source.count + 1) == nil)
            #expect(LeanParser.scanTrivia(source, at: -1) == nil)
        }
    }

    private func requireLeanScanner() throws {
        let space = try #require(LeanParser.scanTrivia(Data([0x20]), at: 0))
        #expect(space.kind == .spaces)
        #expect(space.end == 1)
    }

    private func expectParity(_ source: Data) {
        let swift = lex(source, useLean: false)
        let lean = lex(source, useLean: true)
        #expect(lean.tokens == swift.tokens)
        #expect(lean.names == swift.names)
        #expect(lean.diagnostics == swift.diagnostics)
    }

    private func lex(_ source: Data, useLean: Bool) -> (tokens: [Token], names: [String], diagnostics: [Diagnostic]) {
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let scanner: KotlinLexer.TriviaScanner
        if useLean {
            scanner = LeanParser.scanTrivia
        } else {
            scanner = referenceTrivia
        }
        let tokens = KotlinLexer(
            file: FileID(rawValue: 0), source: source, interner: interner, diagnostics: diagnostics,
            triviaScanner: scanner
        ).lexAll()
        return (tokens, interner.snapshotValues(), diagnostics.diagnostics)
    }
}

private func referenceTrivia(_ source: Data, at start: Int) -> (kind: LeanParser.TriviaKind, end: Int)? {
    let suffix = source[start...]
    switch source[start] {
    case 32, 9:
        return (source[start] == 32 ? .spaces : .tabs, suffix.drop(while: { $0 == source[start] }).startIndex)
    case 13:
        return (.newline, start + (suffix.starts(with: [13, 10]) ? 2 : 1))
    case 10:
        return (.newline, start + 1)
    default:
        if start == 0 && suffix.starts(with: [35, 33]) { return (.shebang, suffix.firstIndex(of: 10) ?? source.endIndex) }
        if suffix.starts(with: [47, 47]) { return (.lineComment, suffix.firstIndex(of: 10) ?? source.endIndex) }
        if suffix.starts(with: [47, 42]) { return (.blockComment, start) }
        return (.stop, start)
    }
}
