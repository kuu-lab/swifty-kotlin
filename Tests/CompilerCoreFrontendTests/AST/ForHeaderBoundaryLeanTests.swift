@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ForHeaderBoundaryLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }
    private var inKeyword: UInt64 { bit(0) }
    private var lparen: UInt64 { bit(1) }
    private var rparen: UInt64 { bit(2) }
    private var comma: UInt64 { bit(8) }

    private func scan(_ words: [UInt64]) -> ForHeaderBoundaryScan? {
        LeanParser.forHeaderBoundary([UInt64(words.count)] + words)
    }

    @Test
    func bridgeKeepsNestedInInsideParentheses() throws {
        let result = try #require(scan([lparen, inKeyword, rparen, inKeyword]))
        #expect(result.stop == .inKeyword)
        #expect(result.stopOffset == 3)
        #expect(result.commaOffsets.isEmpty)
    }

    @Test
    func bridgeReportsOnlyOuterCommas() throws {
        let nested = try #require(scan([lparen, comma, rparen, inKeyword]))
        #expect(nested.stopOffset == 3)
        #expect(nested.commaOffsets.isEmpty)

        let outer = try #require(scan([comma, 0, inKeyword]))
        #expect(outer.stopOffset == 2)
        #expect(outer.commaOffsets == [0])
    }

    @Test
    func bridgeStopsAtOuterClosingParenthesis() throws {
        let result = try #require(scan([lparen, comma, rparen, rparen, inKeyword]))
        #expect(result.stop == .rparen)
        #expect(result.stopOffset == 3)
        #expect(result.commaOffsets.isEmpty)
    }

    @Test
    func validDestructuringAndTypedHeadersParseWithoutCommaDiagnostics() throws {
        for source in [
            "for (i in x) { }",
            "for ((i, j) in x) { }",
            "for (m: Map<K, List<V>> in x) { }",
            "for (m: Map<in K, V> in x) { }",
            "for (f: (Int, Int) -> Unit in x) { }",
        ] {
            let lexed = lex(source)
            let parser = BuildASTPhase.ExpressionParser(
                tokens: lexed.tokens.dropLast(),
                interner: lexed.interner,
                astArena: ASTArena(),
                diagnostics: lexed.diagnostics
            )
            #expect(parser.parse() != nil, "\(source)")
            #expect(lexed.diagnostics.diagnostics.isEmpty, "\(source): \(lexed.diagnostics.diagnostics)")
        }
    }

    @Test
    func recoveryHeaderReportsOuterCommaOncePerComma() throws {
        let lexed = lex("for (i, j in x) { }")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let commaErrors = lexed.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0004" && $0.message == "Unexpected ',' in 'for' loop header."
        }
        #expect(commaErrors.count == 1, "\(lexed.diagnostics.diagnostics)")
    }
}
