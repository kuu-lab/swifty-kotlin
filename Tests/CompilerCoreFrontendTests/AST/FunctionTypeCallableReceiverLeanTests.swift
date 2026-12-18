#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FunctionTypeCallableReceiverLeanTests {

    private func parseExpression(_ source: String) throws -> (
        arena: ASTArena, expr: ExprID, parser: BuildASTPhase.ExpressionParser, diagnosticsCount: Int
    ) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        return (arena, expr, parser, lexed.diagnostics.diagnostics.count)
    }

    @Test
    func functionTypeCallableReferenceKeepsReceiverTypeAST() throws {
        let (arena, expr, parser, diagnosticsCount) = try parseExpression("(Int.() -> String)::baz")
        guard case let .callableRef(receiver, member, _) = arena.expr(expr) else {
            Issue.record("Expected a callable reference")
            return
        }
        #expect(receiver == nil)
        let typeRef = try #require(arena.callableRefReceiverTypeRef(for: expr))
        guard case .functionType = arena.typeRef(typeRef) else {
            Issue.record("Expected a function type receiver")
            return
        }
        #expect(parser.current() == nil)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func rejectedLookaheadFallsBackToParenthesizedValueReceiver() throws {
        let (arena, expr, parser, diagnosticsCount) = try parseExpression("(box)::echo")
        guard case let .callableRef(receiver, _, _) = arena.expr(expr) else {
            Issue.record("Expected a callable reference")
            return
        }
        #expect(receiver != nil)
        #expect(arena.callableRefReceiverTypeRef(for: expr) == nil)
        #expect(parser.current() == nil)
        #expect(diagnosticsCount == 0)
    }
}
#endif
