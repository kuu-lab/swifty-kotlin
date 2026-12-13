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
struct LexerTriviaLeanParityTests {
    @Test
    func invalidUTF8KeepsTriviaByteBoundaries() throws {
        let source = Data([0x23, 0x21, 0xFF, 0x0A, 0x2F, 0x2F, 0x80, 0x0A, 0x2F, 0x2A, 0xFE])
        let shebang = try #require(LeanParser.scanTrivia(source, at: 0))
        #expect(shebang.kind == .shebang)
        #expect(shebang.end == 3)

        let lineComment = try #require(LeanParser.scanTrivia(source, at: 4))
        #expect(lineComment.kind == .lineComment)
        #expect(lineComment.end == 7)

        let blockComment = try #require(LeanParser.scanTrivia(source, at: 8))
        #expect(blockComment.kind == .blockComment)
        #expect(blockComment.end == 8)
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
        let output = lex(Data((prefix + "name").utf8))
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

    private func lex(_ source: Data) -> (tokens: [Token], names: [String], diagnostics: [Diagnostic]) {
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(
            file: FileID(rawValue: 0), source: source, interner: interner, diagnostics: diagnostics,
            triviaScanner: LeanParser.scanTrivia
        ).lexAll()
        return (tokens, interner.snapshotValues(), diagnostics.diagnostics)
    }
}

@Suite
struct UnicodeByteScanLeanTests {
    @Test
    func unavailableScannersAreDistinctFromInvalidInput() {
        #expect(isUnavailable(LeanParser.decodeUnicodeEscapeScanResult(nil)))
        #expect(isUnavailable(LeanParser.decodeUnicodeEscapeScanResult(UInt64.max)))
        #expect(isInvalidInput(LeanParser.decodeUnicodeEscapeScanResult(0)))
        #expect(isUnavailable(LeanParser.decodeUTF8ScalarScanResult(nil)))
        #expect(isUnavailable(LeanParser.decodeUTF8ScalarScanResult(UInt64.max)))
        #expect(isInvalidInput(LeanParser.decodeUTF8ScalarScanResult(0)))
    }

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

private func makeLexer(_ source: Data) -> KotlinLexer {
    let sourceManager = SourceManager()
    let file = sourceManager.addFile(path: "KUU-4808-benchmark.kt", contents: source)
    return KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine())
}

private func nanoseconds(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) * 1_000_000_000 + Double(components.attoseconds) / 1_000_000_000
}

private func isUnavailable<Value>(_ result: LeanByteScanResult<Value>) -> Bool {
    if case .unavailable = result { return true }
    return false
}

private func isInvalidInput<Value>(_ result: LeanByteScanResult<Value>) -> Bool {
    if case .invalidInput = result { return true }
    return false
}
