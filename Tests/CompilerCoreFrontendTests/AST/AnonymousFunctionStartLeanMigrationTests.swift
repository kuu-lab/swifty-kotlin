@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AnonymousFunctionStartLeanMigrationTests {
    @Test(arguments: [
        ("fun (x: T) {}", true),
        ("fun <T> (x: T) {}", true),
        ("fun T.(x: T) {}", true),
        ("fun (T).(x: T) {}", true),
        ("fun named(x: T) {}", false),
        ("fun (T).named(x: T) {}", false),
        ("fun <T> (T)?.named(x: T) {}", false),
        ("fun ; (x: T)", false),
        ("fun = (x: T)", false),
        ("val (x: T)", false),
        ("fun", false),
    ] as [(String, Bool)])
    func astLookaheadUsesParserLeanContract(source: String, expected: Bool) throws {
        let tokens = lex(source).tokens
        let actual = BuildASTPhase.ExpressionParser.isAnonymousFunctionLiteralStart(
            tokens: tokens, at: tokens.startIndex
        )
        #expect(actual == expected, Comment(rawValue: source.debugDescription))
    }

    @Test
    func nonZeroBasedTokenSliceIsRebasedForLeanLookahead() {
        let tokens = lex("anchor fun(x: T) {}").tokens
        let slice = tokens[1...]
        #expect(LeanParser.isAnonymousFunctionExpressionStart(
            tokens: slice, at: slice.startIndex, diagnostics: nil
        ))
    }

    @Test
    func parenthesizedReceiverNamedFunctionIsNotClaimedAsAnonymous() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun (String).named(): String = this
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        #expect(topLevelFunction(named: "named", in: ast, interner: ctx.interner) != nil)
    }

    @Test
    func anonymousFunctionExpressionStillParses() throws {
        let (ast, ctx) = try buildASTModule(from: """
        val f = fun(x: Int): Int = x
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        #expect(!ast.arena.snapshot().anonymousFunctionExpressions.isEmpty)
    }
}
