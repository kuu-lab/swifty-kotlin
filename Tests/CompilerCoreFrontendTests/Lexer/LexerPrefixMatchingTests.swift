@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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
