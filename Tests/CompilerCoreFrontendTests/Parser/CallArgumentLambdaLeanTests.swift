@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: ["{ 1 }", "({ 1 })"])
    func callArgumentLambdaKeepsTheCalleeLabel(expression: String) throws {
        let lexed = lex("name = \(expression), next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let callee = lexed.interner.intern("callee")
        let argument = try #require(parser.parseCallArgument(implicitLambdaLabel: callee))
        guard case let .lambdaLiteral(_, _, label, _) = arena.expr(argument.expr) else {
            Issue.record("Expected a lambda argument")
            return
        }
        #expect(label == callee)
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func parenthesizedLambdaFallbackReparsesAnOrdinaryCall() throws {
        let lexed = lex("name = ({ 1 }()), next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let argument = try #require(parser.parseCallArgument(implicitLambdaLabel: lexed.interner.intern("callee")))
        guard case let .call(callee, _, args, _) = arena.expr(argument.expr),
              case let .lambdaLiteral(_, _, label, _) = arena.expr(callee)
        else {
            Issue.record("Expected an ordinary parenthesized call of a lambda")
            return
        }
        #expect(label == nil)
        #expect(args.isEmpty)
        #expect(arena.isParenthesized(argument.expr))
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func parenthesizedLambdaCallAndAdditionStayInOneArgument() throws {
        let lexed = lex("({ 1 })() + 2, next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let argument = try #require(parser.parseCallArgument())
        guard case let .binary(.add, lhs, rhs, _) = arena.expr(argument.expr),
              case let .call(callee, _, arguments, _) = arena.expr(lhs),
              case .lambdaLiteral = arena.expr(callee),
              case .intLiteral(2, _) = arena.expr(rhs)
        else {
            Issue.record("Expected a lambda invocation followed by addition")
            return
        }
        #expect(arguments.isEmpty)
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}
