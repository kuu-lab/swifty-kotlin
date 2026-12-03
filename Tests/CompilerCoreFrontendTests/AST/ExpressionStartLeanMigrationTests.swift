@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ExpressionStartLeanMigrationTests {
    @Test
    func acceptedTokensMatchLegacySet() throws {
        for source in [
            "name", "`escaped`", "1", "1L", "1u", "1UL", "1.0f", "1.0", "'c'",
            "\"text\"", "\"\"\"text\"\"\"", "$\"text\"", "$\"\"\"text\"\"\"",
            "true", "false", "null", "if", "when", "try", "throw", "return",
            "for", "while", "do", "super", "this", "object", "value", "or",
            "(", "{", "[", "-", "+", "!", "::",
        ] {
            let token = try #require(lex(source).tokens.first)
            #expect(LeanParser.canStartExpression(token, diagnostics: nil), Comment(rawValue: source.debugDescription))
        }
    }

    @Test
    func nonExpressionTokensStop() throws {
        for source in [")", "]", ",", ".", "?", "="] {
            let token = try #require(lex(source).tokens.first)
            #expect(!LeanParser.canStartExpression(token, diagnostics: nil), Comment(rawValue: source.debugDescription))
        }
    }

    @Test
    func modifierKeywordRemainsAvailableAsInfixRHS() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() = 0 or value
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .memberCall(_, callee, _, args, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected the modifier-like identifier to remain a valid infix RHS")
            return
        }
        #expect(ctx.interner.resolve(callee) == "or")
        #expect(args.count == 1)
    }
}
