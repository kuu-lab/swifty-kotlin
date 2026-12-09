@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct BacktickedIdentifierLeanTests {
    private let file = FileID(rawValue: 13)
    private let interner = StringInterner()

    @Test
    func matchesSwiftAtFirstDelimiterAndEOF() throws {
        let source = Data("  `` `two words``é🙂`tail `unterminated\n雪".utf8)
        for bodyStart in [3, 6, 17, 30] {
            try #require(LeanParser.scanBacktickedIdentifier(source, bodyStart) != nil)
        }

        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: file, source: source, interner: interner, diagnostics: diagnostics).lexAll()
        #expect(tokens == [
            Token(kind: .backtickedIdentifier(interner.intern("")), range: range(2, 4), leadingTrivia: [.spaces(2)]),
            Token(kind: .backtickedIdentifier(interner.intern("two words")), range: range(5, 16), leadingTrivia: [.spaces(1)]),
            Token(kind: .backtickedIdentifier(interner.intern("é🙂")), range: range(16, 24)),
            Token(kind: .identifier(interner.intern("tail")), range: range(24, 28)),
            Token(kind: .backtickedIdentifier(interner.intern("unterminated\n雪")), range: range(29, 46), leadingTrivia: [.spaces(1)]),
            Token(kind: .eof, range: range(46, 46)),
        ])
        #expect(diagnostics.diagnostics == [unterminatedDiagnostic(range(29, 46))])

        let fallbackDiagnostics = DiagnosticEngine()
        let fallbackTokens = KotlinLexer(
            file: file, source: source, interner: interner, diagnostics: fallbackDiagnostics,
            backtickedIdentifierScanner: { _, _ in nil }
        ).lexAll()
        #expect(fallbackTokens.map(\.kind) == [.eof])
        #expect(fallbackDiagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0008"])
    }

    @Test
    func distinguishesEmptyClosedBodyFromOpeningBacktickAtEOF() throws {
        for (source, needsDiagnostic) in [("``", false), ("`", true)] {
            let bytes = Data(source.utf8)
            let end = bytes.count
            let outcome = try #require(LeanParser.scanBacktickedIdentifier(bytes, 1))
            #expect(outcome.end == end)
            #expect(outcome.needsDiagnostic == needsDiagnostic)

            let diagnostics = DiagnosticEngine()
            let tokens = KotlinLexer(file: file, source: bytes, interner: interner, diagnostics: diagnostics).lexAll()
            #expect(tokens == [
                Token(kind: .backtickedIdentifier(interner.intern("")), range: range(0, end)),
                Token(kind: .eof, range: range(end, end)),
            ])
            #expect(diagnostics.diagnostics == (needsDiagnostic ? [unterminatedDiagnostic(range(0, end))] : []))
        }
    }

    @Test
    func scansOffsetsInBorrowedDataSlice() throws {
        let source = Data("xx`abc`rest".utf8).dropFirst(2)
        let outcome = try #require(LeanParser.scanBacktickedIdentifier(source, 1))
        #expect(outcome.end == 5)
        #expect(!outcome.needsDiagnostic)
    }

    @Test
    func scansLongUnterminatedBodiesWithoutCopyingTheSuffix() throws {
        let source = Data(("`" + String(repeating: "a", count: 16_384)).utf8)
        let outcome = try #require(LeanParser.scanBacktickedIdentifier(source, 1))
        #expect(outcome.end == source.count)
        #expect(outcome.needsDiagnostic)
    }

    private func range(_ start: Int, _ end: Int) -> SourceRange {
        SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
    }

    private func unterminatedDiagnostic(_ range: SourceRange) -> Diagnostic {
        Diagnostic(
            severity: .error, code: "KSWIFTK-LEX-0002",
            message: "Unterminated backticked identifier.", primaryRange: range, secondaryRanges: []
        )
    }
}

@Suite
struct LexerIdentifierClassificationTests {
    @Test
    func repeatedNamesKeepTheirClassificationTriviaAndRanges() {
        let (tokens, interner, diagnostics) = lex("when by item\n\twhen by item")
        let expectedKinds: [TokenKind] = [.keyword(.when), .softKeyword(.by), .identifier(interner.intern("item"))]
        #expect(tokens.map(\.kind) == expectedKinds + expectedKinds + [.eof])
        #expect(tokens.map { $0.range.start.offset } == [0, 5, 8, 14, 19, 22, 26])
        #expect(tokens.map { $0.range.end.offset } == [4, 7, 12, 18, 21, 26, 26])
        #expect(tokens.map(\.leadingTrivia) == [[], [.spaces(1)], [.spaces(1)], [.newline, .tabs(1)], [.spaces(1)], [.spaces(1)], []])
        #expect(!diagnostics.hasError)
    }

    @Test
    func keywordSpellingRemainsAnIdentifierInBackticksAndSimpleTemplates() {
        let (tokens, interner, diagnostics) = lex("when by `when` `by` \"$when$by\" when by")
        let whenID = interner.intern("when")
        let byID = interner.intern("by")
        #expect(tokens.map(\.kind) == [
            .keyword(.when), .softKeyword(.by),
            .backtickedIdentifier(whenID), .backtickedIdentifier(byID),
            .stringQuote, .templateSimpleNameStart, .identifier(whenID),
            .templateSimpleNameStart, .identifier(byID), .stringQuote,
            .keyword(.when), .softKeyword(.by), .eof,
        ])
        #expect(!diagnostics.hasError)
    }

    @Test
    func dollarIsRejectedOutsideStringTemplates() {
        let result = lex("""
        val a$b = 1
        val $x = 2
        val `$x` = 3
        val text = "$a$b"
        """)
        let aID = result.interner.intern("a")
        let bID = result.interner.intern("b")
        let xID = result.interner.intern("x")
        let escapedDollarID = result.interner.intern("$x")
        let textID = result.interner.intern("text")

        #expect(result.tokens.map(\.kind) == [
            .keyword(.val), .identifier(aID), .identifier(bID), .symbol(.assign), .intLiteral("1"),
            .keyword(.val), .identifier(xID), .symbol(.assign), .intLiteral("2"),
            .keyword(.val), .backtickedIdentifier(escapedDollarID), .symbol(.assign), .intLiteral("3"),
            .keyword(.val), .identifier(textID), .symbol(.assign),
            .stringQuote, .templateSimpleNameStart, .identifier(aID),
            .templateSimpleNameStart, .identifier(bID), .stringQuote, .eof,
        ])
        #expect(result.diagnostics.diagnostics.map(\.code) == [
            "KSWIFTK-LEX-0001", "KSWIFTK-LEX-0001",
        ])
    }

    @Test
    func repeatedIdentifiersUseTheirOwnInterner() {
        let firstInterner = StringInterner()
        let secondInterner = StringInterner()
        secondInterner.preload(["seed", "another"])
        var identifiers: [InternedString] = []
        for interner in [firstInterner, secondInterner] {
            let tokens = lex("item item", interner: interner).tokens
            let expected = interner.intern("item")
            #expect(tokens.map(\.kind) == [.identifier(expected), .identifier(expected), .eof])
            identifiers.append(expected)
        }
        #expect(identifiers[0] != identifiers[1])
    }
}

@Suite
struct LexerIdentifierLeanParityTests {
    @Test
    func recognizesEveryKeywordAndIdentifierExtension() throws {
        let keywords = Keyword.allCases.map(\.rawValue)
        let softKeywords = SoftKeyword.allCases.map(\.rawValue)
        let words = (keywords + softKeywords).flatMap { word in
            [word, "\(word)0", "\(word)_", "\(word)猫", "\(word.dropLast())"]
        }
        let line = words.joined(separator: ";")
        let source = Data("\(line)\n\t\(line)".utf8)

        let result = try compareLexers(source)
        #expect(result.diagnostics.isEmpty)
        let wordTokens = result.tokens.filter { $0.kind != .symbol(.semicolon) && $0.kind != .eof }
        #expect(wordTokens.map { $0.range.end.offset - $0.range.start.offset } == (words + words).map(\.utf8.count))
    }

    @Test
    func preservesDiagnosticsAndUTF8ByteBoundaries() throws {
        var source = Data("when\u{0000}by\u{0024}猫😀9; café cafe\u{301}; \"\u{0024}when ${by}\"; val".utf8)
        source.append(contentsOf: [0xFF, 0x80])
        source.append(contentsOf: Data(" in!".utf8))
        source.append(contentsOf: Data(String(repeating: "x", count: 65_536).utf8))
        let result = try compareLexers(source)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LEX-0001", "KSWIFTK-LEX-0001"])
        let names = result.interner.snapshotValues().map { Array($0.utf8) }
        #expect(names.contains(Array("café".utf8)))
        #expect(names.contains(Array("cafe\u{301}".utf8)))
        #expect(names.contains(Array("val��".utf8)))
        #expect(result.tokens.last?.range.end.offset == source.count)
        #expect(result.tokens.dropLast().last.map { $0.range.end.offset - $0.range.start.offset } == 65_536)
    }

    private func compareLexers(_ source: Data) throws -> (
        tokens: [Token], interner: StringInterner, diagnostics: [Diagnostic]
    ) {
        let file = FileID(rawValue: 0)
        let probe = Data("when".utf8).withUnsafeBytes { buffer in
            LeanParser.recognizeIdentifier(buffer.bindMemory(to: UInt8.self))
        }
        let encoded = try #require(probe)
        try #require(encoded >> 8 == 4)
        let lean = KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine())
        let tokens = lean.lexAll()
        let diagnostics = lean.diagnostics.diagnostics

        let uncached = KotlinLexer(
            file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine()
        )
        var uncachedTokens: [Token] = []
        while uncached.offset < uncached.byteCount() {
            uncached.identifierIDs.removeAll(keepingCapacity: true)
            let trivia = uncached.consumeTrivia()
            uncachedTokens.append(contentsOf: uncached.scanNextTokens(leadingTrivia: trivia))
        }
        uncachedTokens.append(contentsOf: uncached.lexAll())
        #expect(tokens == uncachedTokens)
        #expect(diagnostics == uncached.diagnostics.diagnostics)
        #expect(lean.interner.snapshotValues().map { Array($0.utf8) }
            == uncached.interner.snapshotValues().map { Array($0.utf8) })
        return (tokens, lean.interner, diagnostics)
    }
}

@Suite
struct LexerLeanUnavailableFallbackTests {
    @Test(arguments: ["?:: !!isx !!is !!in_ !!in ===", "\"${+}\"", "$$\"$${+}\""])
    func unavailableSymbolRecognizerReportsLeanDiagnostic(source: String) {
        let diagnostics = DiagnosticEngine()
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data(source.utf8),
            interner: StringInterner(), diagnostics: diagnostics,
            symbolRecognizer: { _, _, _, _, _, _ in nil }
        )
        let tokens = lexer.lexAll()
        #expect(tokens.map(\.kind) == [.eof])
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0008"])
    }
}

@Suite
struct LexerPrefixMatchingTests {
    private static let legacySymbolTable: [(String, Symbol)] = [
        ("..<", .dotDotLt),
        ("??", .questionQuestion),
        ("?.", .questionDot),
        ("?:", .questionColon),
        ("!!", .bangBang),
        ("::", .doubleColon),
        ("=>", .fatArrow),
        ("->", .arrow),
        ("&&", .ampAmp),
        ("||", .barBar),
        ("===", .tripleEqual),
        ("!==", .notTripleEqual),
        ("==", .equalEqual),
        ("!=", .bangEqual),
        ("<=", .lessOrEqual),
        (">=", .greaterOrEqual),
        ("+=", .plusAssign),
        ("-=", .minusAssign),
        ("*=", .starAssign),
        ("/=", .slashAssign),
        ("%=", .percentAssign),
        ("++", .plusPlus),
        ("--", .minusMinus),
        ("..", .dotDot),
    ]

    private static let legacySymbolsByFirstByte: [UInt8: [(bytes: [UInt8], symbol: Symbol)]] = {
        var grouped: [UInt8: [(bytes: [UInt8], symbol: Symbol)]] = [:]
        for (literal, symbol) in legacySymbolTable {
            let bytes = Array(literal.utf8)
            grouped[bytes[0], default: []].append((bytes, symbol))
        }
        return grouped
    }()

    private static let legacySingleCharSymbols: [UInt8: Symbol] = [
        0x26: .amp,
        0x2B: .plus,
        0x2D: .minus,
        0x2A: .star,
        0x2F: .slash,
        0x25: .percent,
        0x21: .bang,
        0x3D: .assign,
        0x3C: .lessThan,
        0x3E: .greaterThan,
        0x2E: .dot,
        0x2C: .comma,
        0x3B: .semicolon,
        0x3A: .colon,
        0x28: .lParen,
        0x29: .rParen,
        0x5B: .lBracket,
        0x5D: .rBracket,
        0x7B: .lBrace,
        0x7D: .rBrace,
        0x40: .at,
        0x23: .hash,
        0x3F: .question,
    ]

    private static func legacySymbolKind(_ lexer: KotlinLexer) -> Symbol? {
        guard lexer.offset < lexer.byteCount() else { return nil }
        let ch = lexer.byte(at: lexer.offset)
        if (lexer.starts(with: "!!is", at: lexer.offset) || lexer.starts(with: "!!in", at: lexer.offset)),
           !lexer.isIdentifierContinue(lexer.byte(at: lexer.offset + 4))
        {
            lexer.offset += 1
            return .bang
        }
        if lexer.starts(with: [0x3F, 0x3A, 0x3A], at: lexer.offset) {
            lexer.offset += 1
            return .question
        }
        for candidate in legacySymbolsByFirstByte[ch] ?? [] where lexer.starts(with: candidate.bytes, at: lexer.offset) {
            lexer.offset += candidate.bytes.count
            return candidate.symbol
        }
        if let symbol = legacySingleCharSymbols[ch] {
            lexer.offset += 1
            return symbol
        }
        return nil
    }

    @Test(arguments: [
        ("====", [Symbol.tripleEqual, .assign]),
        ("!===", [Symbol.notTripleEqual, .assign]),
        ("!!=", [Symbol.bangBang, .assign]),
        ("..<=..", [Symbol.dotDotLt, .assign, .dotDot]),
        ("???...", [Symbol.questionQuestion, .questionDot, .dotDot]),
        ("->--=-", [Symbol.arrow, .minusMinus, .assign, .minus]),
        (":::", [Symbol.doubleColon, .colon]),
        ("&", [Symbol.amp]),
        (".", [Symbol.dot]),
        ("?", [Symbol.question]),
    ])
    func adjacentSymbolsKeepLongestMatchAndByteRanges(source: String, expected: [Symbol]) {
        let (tokens, _, diagnostics) = lex(source)
        #expect(tokens.map(\.kind) == expected.map { .symbol($0) } + [.eof])
        #expect(!diagnostics.hasError)
        var start = 0
        for (token, symbol) in zip(tokens, expected) {
            let end = start + symbol.rawValue.utf8.count
            #expect(token.range.start.offset == start)
            #expect(token.range.end.offset == end)
            #expect(token.leadingTrivia.isEmpty)
            #expect(token.trailingTrivia.isEmpty)
            start = end
        }
        #expect(tokens.last?.range.start.offset == source.utf8.count)
        #expect(tokens.last?.range.end.offset == source.utf8.count)
    }

    @Test
    func prefixComparisonHandlesUTF8AndEndOfInput() {
        let source = "xé🙂//"
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data(source.utf8),
            interner: StringInterner(), diagnostics: DiagnosticEngine()
        )
        #expect(lexer.starts(with: "é🙂", at: 1))
        #expect(!lexer.starts(with: "é🙂", at: 2))
        #expect(lexer.starts(with: "//", at: 7))
        #expect(!lexer.starts(with: "//", at: 8))
        #expect(!lexer.starts(with: "/", at: 9))
        #expect(lexer.starts(with: "", at: 9))
        #expect(!lexer.starts(with: "", at: 10))
        #expect(!lexer.starts(with: "x", at: -1))
    }

    @Test
    func leanSymbolRecognitionMatchesLegacySwiftKindsAndWidths() {
        var sources = Set(Symbol.allCases.map(\.rawValue))
        for symbol in Symbol.allCases {
            for suffix in ["", "+", "x", "_", "0", "é"] {
                sources.insert(symbol.rawValue + suffix)
            }
        }
        sources.formUnion([
            "!!is", "!!in", "!!is ", "!!in\n", "!!island", "!!invariant", "!!is7", "!!in_",
            "!!isé", "!!iné", "!! is", "!! in", "?::", "?:::", "é+",
        ])

        for source in sources.sorted() {
            let bytes = Data(source.utf8)
            let current = KotlinLexer(
                file: FileID(rawValue: 0), source: bytes,
                interner: StringInterner(), diagnostics: DiagnosticEngine()
            )
            let legacy = KotlinLexer(
                file: FileID(rawValue: 0), source: bytes,
                interner: StringInterner(), diagnostics: DiagnosticEngine()
            )
            let expected = Self.legacySymbolKind(legacy)
            #expect(current.symbolKind() == expected)
            #expect(current.offset == legacy.offset)
        }
    }

    @Test
    func specialSymbolPrioritiesPreserveTokenRanges() {
        let result = lex("?:: !!is !!in !!island !!in42")
        let symbols = result.tokens.filter { token in
            if case .symbol = token.kind { return true }
            return false
        }

        #expect(symbols.map(\.kind) == [
            .symbol(.question), .symbol(.doubleColon), .symbol(.bang), .symbol(.bang),
            .symbol(.bang), .symbol(.bang), .symbol(.bangBang), .symbol(.bangBang),
        ])
        #expect(symbols.map(\.range.start.offset) == [0, 1, 4, 5, 9, 10, 14, 23])
        #expect(symbols.map(\.range.end.offset) == [1, 3, 5, 6, 10, 11, 16, 25])
        #expect(!result.diagnostics.hasError)
    }

    @Test
    func unmatchedSymbolRecognitionDoesNotAdvanceOffset() {
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data("é".utf8),
            interner: StringInterner(), diagnostics: DiagnosticEngine()
        )

        #expect(lexer.symbolKind() == nil)
        #expect(lexer.offset == 0)
        #expect(lexer.symbolKind() == nil)
        #expect(lexer.offset == 0)
    }

    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SymbolRecognitionScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SymbolRecognitionScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SymbolRecognitionScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        let input = SymbolRecognitionInput(first: 0x3D, second: 0x3D, third: 0x3D, fourth: 0, fifth: 0, count: 3)
        if let result = scalar?.call(input) {
            #expect(result.matched == 1)
            #expect(result.consumed == 3)
        } else {
            Issue.record("scalar binding unavailable")
        }
    }

}
