@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BalancedAnonymousFunctionDelimiterTests {
    @Test(arguments: [
        ("(x(y)) tail", false, 6),
        ("({}) tail", false, 4),
        ("(x} tail", false, 4),
        ("(", false, 1),
        ("{x{y}} tail", true, 6),
        ("{(x)} tail", true, 5),
        ("{x) tail", true, 4),
        ("{", true, 1),
        ("tail", false, 0),
        ("tail", true, 0),
        ("", false, 0),
        ("", true, 0),
    ])
    func skipBalancedRetainsCursorAtMatchingCloseOrEOF(
        _ source: String, _ braces: Bool, _ consumed: Int
    ) {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        if braces {
            parser.skipBalanced(open: .lBrace, close: .rBrace)
        } else {
            parser.skipBalanced(open: .lParen, close: .rParen)
        }
        #expect(parser.index == tokens.startIndex + consumed)
        #expect(parser.current()?.kind == tokens.dropFirst(consumed).first?.kind)
    }
}
