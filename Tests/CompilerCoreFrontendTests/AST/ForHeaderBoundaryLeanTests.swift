import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ForHeaderBoundaryLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }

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
