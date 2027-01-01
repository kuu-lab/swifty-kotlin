@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LineCommentScanLeanTests {
    @Test(arguments: ["\n", "\r", "\r\n"], [false, true])
    func commentsLeaveNewlineForTriviaScanner(newline: String, shebang: Bool) throws {
        let comment = shebang ? "#!/x}" : "// x}"
        let source = comment + newline + "x"
        let bytes = Data(source.utf8)
        let commentEnd = comment.utf8.count
        let tokenStart = commentEnd + newline.utf8.count
        let scan = try #require(LeanParser.scanTrivia(bytes, at: 0))
        #expect(scan.kind == (shebang ? .shebang : .lineComment))
        #expect(scan.end == commentEnd)
        let newlineScan = try #require(LeanParser.scanTrivia(bytes, at: commentEnd))
        #expect(newlineScan.kind == .newline)
        #expect(newlineScan.end == tokenStart)
        let file = FileID(rawValue: 16)
        let interner = StringInterner()
        let (tokens, diagnostics) = lexInFixture(file, interner, source)
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens == [
            Token(kind: .identifier(interner.intern("x")), range: lexerFixtureRange(file, tokenStart, tokenStart + 1),
                  leadingTrivia: [shebang ? .shebang(comment) : .lineComment(comment), .newline]),
            Token(kind: .eof, range: lexerFixtureRange(file, tokenStart + 1, tokenStart + 1)),
        ])
        let atEOF = try #require(LeanParser.scanTrivia(Data(comment.utf8), at: 0))
        #expect(atEOF.kind == scan.kind)
        #expect(atEOF.end == commentEnd)
    }
}

@Suite
struct BlockCommentScanLeanTests {
    @Test
    func typedBlockCommentScanRetainsBytePayloadAndConsumedLength() throws {
        let cases: [(String, Bool, Int)] = [
            ("x*/rest", true, 3), ("a/*b*/c*/tail", true, 9),
            ("/*/x*/", false, 6), ("*/*/more", true, 2),
            ("never closed", false, 12), ("", false, 0),
            ("/*/*/*a*/*/*/z*/end", true, 16), ("*//**/", true, 2),
            ("a*b/c*/", true, 7),
        ]
        for (source, terminated, consumed) in cases {
            let outcome = try #require(LeanParser.blockCommentScan(bytes: Array(source.utf8)))
            #expect(outcome.terminated == terminated)
            #expect(outcome.consumed == consumed)
        }
        let highBytes = try #require(LeanParser.blockCommentScan(bytes: [0xff, 0, 42, 47]))
        #expect(highBytes.terminated)
        #expect(highBytes.consumed == 4)
    }

    private let file = FileID(rawValue: 16)
    private let interner = StringInterner()

    @Test
    func simpleBlockCommentIsTrivia() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "/* hi */x")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens == [
            Token(kind: .identifier(interner.intern("x")), range: lexerFixtureRange(file, 8, 9), leadingTrivia: [.blockComment("/* hi */")]),
            Token(kind: .eof, range: lexerFixtureRange(file, 9, 9)),
        ])
    }

    @Test
    func nestedBlockCommentConsumesToOuterClose() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "/* a /* b */ c */x")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens == [
            Token(kind: .identifier(interner.intern("x")), range: lexerFixtureRange(file, 17, 18), leadingTrivia: [.blockComment("/* a /* b */ c */")]),
            Token(kind: .eof, range: lexerFixtureRange(file, 18, 18)),
        ])
    }

    @Test
    func unterminatedBlockCommentDiagnostic() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "x /* never closed")
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LEX-0002" })
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func unfinishedCommentKeepsPreviouslyConsumedTriviaAndCursor() {
        let complete = KotlinLexer(
            file: file, source: Data("  /* ok */\tx".utf8),
            interner: interner, diagnostics: DiagnosticEngine()
        )
        let preceding: [TriviaPiece] = [.spaces(2), .blockComment("/* ok */"), .tabs(1)]
        #expect(complete.consumeTrivia() == preceding)
        #expect(complete.offset == 11)
        #expect(complete.diagnostics.diagnostics.isEmpty)

        let source = "  /* ok */\t/* never"
        let incomplete = KotlinLexer(
            file: file, source: Data(source.utf8),
            interner: interner, diagnostics: DiagnosticEngine()
        )
        #expect(incomplete.consumeTrivia() == preceding)
        #expect(incomplete.offset == source.utf8.count)
        #expect(!incomplete.stoppedForUnavailableScanner)
        #expect(incomplete.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0002"])
        #expect(incomplete.diagnostics.diagnostics.map(\.primaryRange) == [lexerFixtureRange(file, 11, source.utf8.count)])
    }

    @Test
    func adjacentDelimitersNest() throws {
        // `/*/` opens a nested comment, so the outer close comes later.
        let (tokens, diagnostics) = lexInFixture(file, interner, "/*/x*/ */y")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("y")) })
    }

    @Test
    func closeInsideLineCommentIsNotCommentEnd() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "/* a */ // */ \nx")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("x")) })
    }

    @Test
    func deeplyNestedCloses() throws {
        let (tokens, diagnostics) = lexInFixture(file, interner, "/*/*/*a*/*/*/z*/w")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(tokens.contains { $0.kind == .identifier(interner.intern("w")) })
    }
}

@Suite
struct UnicodeByteScanLeanTests {

    @Test
    func slicedSourceUsesTheSameRelativeTokensAndDiagnostics() {
        for (source, expectsError) in [
            (#"/* hi */ val `odd name` = 123; val raw = """$日本語"""; val text = $$"$$name"; // tail"#, false),
            (#"val broken = "\u12""#, true),
        ] {
            let plain = Data(source.utf8)
            let interner = StringInterner()
            for padding in [1, 17, 64] {
                var storage = Data(repeating: 0xFF, count: padding)
                storage.append(plain)
                storage.append(0xFF)
                let slice = storage[padding ..< padding + plain.count]
                let manager = SourceManager()
                let file = manager.addFile(path: "sliced.kt", contents: slice)
                let stored = manager.contents(of: file)
                #expect(stored.startIndex == padding)
                #expect(stored.count == plain.count)

                let expectedDiagnostics = DiagnosticEngine()
                let expected = KotlinLexer(file: file, source: plain, interner: interner, diagnostics: expectedDiagnostics)
                let actualDiagnostics = DiagnosticEngine()
                let actual = KotlinLexer(file: file, source: stored, interner: interner, diagnostics: actualDiagnostics)
                #expect(actual.bytes.startIndex == 0)
                #expect(actual.bytes == plain)
                #expect(actual.lexAll() == expected.lexAll())
                #expect(actualDiagnostics.diagnostics == expectedDiagnostics.diagnostics)
                #expect(expectedDiagnostics.hasError == expectsError)
            }
        }
    }

    @Test
    func characterLiteralValuesRangesAndDiagnosticsRemainStable() {
        let escapedSurrogate = lexBytes([0x27, 0x5C, 0x75, 0x44, 0x38, 0x30, 0x30, 0x27])
        #expect(escapedSurrogate.tokens.map(\.kind) == [.charLiteral(0xD800), .eof])
        #expect(escapedSurrogate.tokens[0].range.start.offset == 0)
        #expect(escapedSurrogate.tokens[0].range.end.offset == 8)
        #expect(escapedSurrogate.diagnostics.isEmpty)

        for (source, expected) in [("u0000", UInt32(0)), ("u0041", 0x41), ("uD800", 0xD800), ("uFFFF", 0xFFFF)] {
            let lexer = makeLexer(Data(source.utf8))
            guard case let .success(scan) = lexer.scanUnicodeEscape(escapeStart: 0) else {
                Issue.record("Expected a valid UTF-16 escape: \(source)")
                continue
            }
            #expect(scan.scalar == expected)
            #expect(scan.length == 5)
        }
        for source in ["", "u123", "u12G4", "x1234"] {
            let lexer = makeLexer(Data(source.utf8))
            guard case .invalidInput = lexer.scanUnicodeEscape(escapeStart: 0) else {
                Issue.record("Expected invalid escape input: \(source)")
                continue
            }
        }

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

    @Test(arguments: [0, 8])
    func templateRecoveryDoesNotSkipByteAfterUnknownCharacter(depth: Int) {
        for (unknownCount, hasName) in [(0, true), (1, true), (1, false), (2, true)] {
            let prefix = Array(repeating: UInt8(0x5C), count: unknownCount)
            let lexer = makeLexer(Data(prefix + (hasName ? [0x61] : []) + [0x7D, 0x78]))
            lexer.templateExpressionNestingDepth = depth
            let result = lexer.scanTemplateExpression()
            let close = unknownCount + (hasName ? 1 : 0)
            let expectedKinds: [TokenKind] = hasName ? [.identifier(lexer.interner.intern("a"))] : []
            #expect(result.tokens.map(\.kind) == expectedKinds)
            if hasName {
                #expect(result.tokens.first?.range == lexer.makeRange(start: unknownCount, end: close))
            }
            #expect(result.closeRange == lexer.makeRange(start: close, end: close + 1))
            #expect(lexer.offset == close + 1)
            #expect(lexer.lexAll().map(\.kind) == [.identifier(lexer.interner.intern("x")), .eof])
            let diagnostics = lexer.diagnostics.diagnostics
            #expect(diagnostics.map(\.code) == Array(repeating: "KSWIFTK-LEX-0001", count: unknownCount))
            #expect(diagnostics.map { $0.primaryRange?.start.offset } == (0 ..< unknownCount).map(Optional.some))
            #expect(diagnostics.map { $0.primaryRange?.end.offset } == (1 ..< unknownCount + 1).map(Optional.some))
        }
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

extension UnicodeByteScanLeanTests {
    @Test(arguments: [0, 8])
    func formFeedIsWhitespaceWithoutBecomingANewline(depth: Int) {
        let source = Data([0x20, 0x0C, 0x0C, 0x09, 0x61, 0x0C, 0x0D, 0x0A, 0x62])
        let lexer = makeLexer(source)
        let tokens = lexer.lexAll()
        #expect(tokens == [
            Token(kind: .identifier(lexer.interner.intern("a")), range: lexer.makeRange(start: 4, end: 5),
                  leadingTrivia: [.spaces(1), .spaces(2), .tabs(1)]),
            Token(kind: .identifier(lexer.interner.intern("b")), range: lexer.makeRange(start: 8, end: 9),
                  leadingTrivia: [.spaces(1), .newline]),
            Token(kind: .eof, range: lexer.makeRange(start: 9, end: 9)),
        ])
        #expect(lexer.bytes == source)
        #expect(lexer.diagnostics.diagnostics.isEmpty)

        let nested = makeLexer(Data([0x0C, 0x61, 0x7D, 0x78]))
        nested.templateExpressionNestingDepth = depth
        let result = nested.scanTemplateExpression()
        #expect(result.tokens == [Token(kind: .identifier(nested.interner.intern("a")),
                                       range: nested.makeRange(start: 1, end: 2), leadingTrivia: [.spaces(1)])])
        #expect(result.closeRange == nested.makeRange(start: 2, end: 3))
        #expect(nested.offset == 3)
        #expect(nested.lexAll().map(\.kind) == [.identifier(nested.interner.intern("x")), .eof])
        #expect(nested.diagnostics.diagnostics.isEmpty)
    }
}

