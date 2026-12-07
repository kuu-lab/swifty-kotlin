@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension AnonymousFunctionStartLeanTests {
    @Test(arguments: [
        ("context(cb: (Int) -> Int) suspend inline fun() = 1", 12 as Int?),
        ("context(x: String) fun(", 6),
        ("context() fun() = 1", 3),
        ("context fun() = 1", nil),
        ("context(cb: (Int) -> Int suspend fun() = 1", nil),
        ("context(x: String) suspend", nil),
        ("context(x: String); fun() = 1", nil),
        ("context(x: String) get fun() = 1", nil),
        ("context(x: String) fun (String).named() = 1", nil),
    ])
    func contextualPrefixReturnsRelativeAnonymousFunctionOffset(_ source: String, _ expected: Int?) {
        let lexed = lex("val f = " + source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropFirst(2).dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        parser.index += 1

        #expect(parser.contextParameterAnonymousFunctionOffset() == expected)
        #expect(!lexed.diagnostics.hasError)
    }
}
