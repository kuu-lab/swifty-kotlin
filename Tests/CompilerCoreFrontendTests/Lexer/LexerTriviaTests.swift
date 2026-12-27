@testable import CompilerCore
import Foundation
import Testing

@Suite
struct BlockCommentScanLeanTests {
    private let file = FileID(rawValue: 16)
    private let interner = StringInterner()

    private func lex(_ source: String) -> (tokens: [Token], diagnostics: DiagnosticEngine) {
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: Data(source.utf8), interner: interner, diagnostics: diagnostics).lexAll()
        return (tokens, diagnostics)
    }

    private func range(_ start: Int, _ end: Int) -> SourceRange {
        SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
    }

    @Test
    func simpleBlockCommentIsTrivia() throws {
        let (tokens, diagnostics) = lex("/* hi */x")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens == [
            Token(kind: .identifier(interner.intern("x")), range: range(8, 9), leadingTrivia: [.blockComment("/* hi */")]),
            Token(kind: .eof, range: range(9, 9)),
        ])
    }

    @Test
    func nestedBlockCommentConsumesToOuterClose() throws {
        let (tokens, diagnostics) = lex("/* a /* b */ c */x")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens == [
            Token(kind: .identifier(interner.intern("x")), range: range(17, 18), leadingTrivia: [.blockComment("/* a /* b */ c */")]),
            Token(kind: .eof, range: range(18, 18)),
        ])
    }

    @Test
    func unterminatedBlockCommentDiagnostic() throws {
        let (tokens, diagnostics) = lex("x /* never closed")
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0002" })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func adjacentDelimitersNest() throws {
        // `/*/` opens a nested comment, so the outer close comes later.
        let (tokens, diagnostics) = lex("/*/x*/ */y")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("y")) })
    }

    @Test
    func closeInsideLineCommentIsNotCommentEnd() throws {
        let (tokens, diagnostics) = lex("/* a */ // */ \nx")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func deeplyNestedCloses() throws {
        let (tokens, diagnostics) = lex("/*/*/*a*/*/*/z*/w")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("w")) })
    }
}

@Suite
struct UnicodeByteScanLeanTests {

    @Test
    func characterLiteralValuesRangesAndDiagnosticsRemainStable() {
        let escapedSurrogate = lexBytes([0x27, 0x5C, 0x75, 0x44, 0x38, 0x30, 0x30, 0x27])
        #expect(escapedSurrogate.tokens.map(\.kind) == [.charLiteral(0xD800), .eof])
        #expect(escapedSurrogate.tokens[0].range.start.offset == 0)
        #expect(escapedSurrogate.tokens[0].range.end.offset == 8)
        #expect(escapedSurrogate.diagnostics.isEmpty)

        let shortEscape = lexBytes([0x27, 0x5C, 0x75, 0x31, 0x27])
        #expect(shortEscape.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(shortEscape.tokens[0].range.start.offset == 0)
        #expect(shortEscape.tokens[0].range.end.offset == 5)
        #expect(shortEscape.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(shortEscape.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(shortEscape.diagnostics[0].primaryRange?.end.offset == 5)

        let nonHexEscape = lexBytes([0x27, 0x5C, 0x75, 0x31, 0x32, 0x47, 0x34, 0x27])
        #expect(nonHexEscape.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(nonHexEscape.tokens[0].range.start.offset == 0)
        #expect(nonHexEscape.tokens[0].range.end.offset == 8)
        #expect(nonHexEscape.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(nonHexEscape.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(nonHexEscape.diagnostics[0].primaryRange?.end.offset == 7)

        let utf8Surrogate = lexBytes([0x27, 0xED, 0xA0, 0x80, 0x27])
        #expect(utf8Surrogate.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(utf8Surrogate.tokens[0].range.start.offset == 0)
        #expect(utf8Surrogate.tokens[0].range.end.offset == 5)
        #expect(utf8Surrogate.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(utf8Surrogate.diagnostics[0].message == "Invalid UTF-8 sequence in character literal.")
        #expect(utf8Surrogate.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(utf8Surrogate.diagnostics[0].primaryRange?.end.offset == 2)

        let truncatedUTF8 = lexBytes([0x27, 0xE2, 0x82, 0x27])
        #expect(truncatedUTF8.tokens.map(\.kind) == [.charLiteral(0), .eof])
        #expect(truncatedUTF8.tokens[0].range.start.offset == 0)
        #expect(truncatedUTF8.tokens[0].range.end.offset == 4)
        #expect(truncatedUTF8.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(truncatedUTF8.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(truncatedUTF8.diagnostics[0].primaryRange?.end.offset == 2)

        let stringShortEscape = lexBytes([0x22, 0x5C, 0x75, 0x31, 0x32, 0x22])
        #expect(stringShortEscape.diagnostics.map(\.code) == ["KSWIFTK-LEX-0003"])
        #expect(stringShortEscape.diagnostics[0].message == "Invalid unicode escape sequence in string literal.")
        #expect(stringShortEscape.diagnostics[0].primaryRange?.start.offset == 1)
        #expect(stringShortEscape.diagnostics[0].primaryRange?.end.offset == 6)
    }

    @Test
    func hotPathTimingsIncludeByteSliceAndResultConversions() {
        let iterations = 20_000
        let unicodeSource = Data([0x27, 0x5C, 0x75, 0x30, 0x30, 0x34, 0x31, 0x27])
        let asciiUTF8Source = Data([0x27, 0x41, 0x27])
        let utf8Source = Data([0x27, 0xE2, 0x82, 0xAC, 0x27])
        let unicodeLexer = makeLexer(unicodeSource)
        let asciiUTF8Lexer = makeLexer(asciiUTF8Source)
        let utf8Lexer = makeLexer(utf8Source)

        _ = unicodeLexer.scanUnicodeEscape(escapeStart: 2)
        _ = asciiUTF8Lexer.scanCharLiteral(leadingTrivia: [], start: 0)
        _ = utf8Lexer.scanCharLiteral(leadingTrivia: [], start: 0)

        var leanUnicodeChecksum: UInt64 = 0
        let leanUnicodeStart = ContinuousClock.now
        for _ in 0 ..< iterations {
            if case let .success(scan) = unicodeLexer.scanUnicodeEscape(escapeStart: 2) {
                leanUnicodeChecksum &+= UInt64(scan.scalar)
            }
        }
        let leanUnicodeTime = ContinuousClock.now - leanUnicodeStart

        var productionASCIIUTF8Checksum: UInt64 = 0
        let productionASCIIUTF8Start = ContinuousClock.now
        for _ in 0 ..< iterations {
            asciiUTF8Lexer.offset = 0
            if case let .charLiteral(value) = asciiUTF8Lexer.scanCharLiteral(leadingTrivia: [], start: 0).kind {
                productionASCIIUTF8Checksum &+= UInt64(value)
            }
        }
        let productionASCIIUTF8Time = ContinuousClock.now - productionASCIIUTF8Start

        var leanUTF8Checksum: UInt64 = 0
        let leanUTF8Start = ContinuousClock.now
        for _ in 0 ..< iterations {
            utf8Lexer.offset = 0
            if case let .charLiteral(value) = utf8Lexer.scanCharLiteral(leadingTrivia: [], start: 0).kind {
                leanUTF8Checksum &+= UInt64(value)
            }
        }
        let leanUTF8Time = ContinuousClock.now - leanUTF8Start

        #expect(leanUnicodeChecksum == UInt64(iterations) * 0x41)
        #expect(productionASCIIUTF8Checksum == UInt64(iterations) * 0x41)
        #expect(leanUTF8Checksum == UInt64(iterations) * 0x20AC)
        print("Unicode escape: \(nanoseconds(leanUnicodeTime) / Double(iterations)) ns/call")
        print("ASCII character literal: \(nanoseconds(productionASCIIUTF8Time) / Double(iterations)) ns/call")
        print("Multibyte character literal: \(nanoseconds(leanUTF8Time) / Double(iterations)) ns/call")
    }

    @Test(arguments: [0, 8])
    func templateReplayRetainsNestedMultiDollarStrings(depth: Int) {
        for (prefix, raw, wrapped) in [("", false, false), ("", true, false), ("$$", false, false),
                                        ("$$", true, false), ("$$$$", false, true), ("$$$$", true, true)]
        {
            let delimiter = raw ? "\"\"\"" : "\""
            let opener = prefix + delimiter
            let body = "a}b"
            let head = wrapped ? "{ " : ""
            let tail = wrapped ? " } " : ""
            let expression = head + opener + body + delimiter + tail
            let lexer = makeLexer(Data((expression + "}x").utf8))
            lexer.templateExpressionNestingDepth = depth
            let result = lexer.scanTemplateExpression()
            let quote: TokenKind = prefix.isEmpty ? (raw ? .rawStringQuote : .stringQuote)
                : (raw ? .multiDollarRawStringQuote(dollarCount: prefix.utf8.count) : .multiDollarStringQuote(dollarCount: prefix.utf8.count))
            let innerKinds: [TokenKind] = [quote, .stringSegment(lexer.interner.intern(body)), quote]
            let expectedKinds: [TokenKind] = wrapped ? [.symbol(.lBrace)] + innerKinds + [.symbol(.rBrace)] : innerKinds
            #expect(result.tokens.map(\.kind) == expectedKinds)
            let inner = result.tokens.dropFirst(wrapped ? 1 : 0).prefix(3)
            let start = head.utf8.count
            let bodyStart = start + opener.utf8.count
            let closeStart = bodyStart + body.utf8.count
            #expect(inner.map(\.range) == [lexer.makeRange(start: start, end: bodyStart),
                                            lexer.makeRange(start: bodyStart, end: closeStart),
                                            lexer.makeRange(start: closeStart, end: closeStart + delimiter.utf8.count)])
            #expect(inner.first?.leadingTrivia == (wrapped ? [.spaces(1)] : []))
            #expect(result.closeRange == lexer.makeRange(start: expression.utf8.count, end: expression.utf8.count + 1))
            #expect(lexer.offset == expression.utf8.count + 1)
            #expect(lexer.lexAll().map(\.kind) == [.identifier(lexer.interner.intern("x")), .eof])
            #expect(lexer.diagnostics.diagnostics.isEmpty)
        }
    }

}

private struct LexerRun {
    let tokens: [Token]
    let diagnostics: [Diagnostic]
}

private func lexBytes(_ bytes: [UInt8]) -> LexerRun {
    let source = Data(bytes)
    let sourceManager = SourceManager()
    let file = sourceManager.addFile(path: "KUU-4808.kt", contents: source)
    let diagnostics = DiagnosticEngine()
    let lexer = KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: diagnostics)
    return LexerRun(tokens: lexer.lexAll(), diagnostics: diagnostics.diagnostics)
}

private func nanoseconds(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) * 1_000_000_000 + Double(components.attoseconds) / 1_000_000_000
}

private func makeLexer(_ source: Data) -> KotlinLexer {
    let sourceManager = SourceManager()
    let file = sourceManager.addFile(path: "KUU-4808-benchmark.kt", contents: source)
    return KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine())
}

