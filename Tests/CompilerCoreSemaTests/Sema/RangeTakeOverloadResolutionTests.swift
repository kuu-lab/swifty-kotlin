@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeTakeOverloadResolutionTests {
    @Test
    func resolvesApplicableTakeOnTypedReceiverAndRangeExpression() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.take(n: Int): Int = n
            fun IntRange.take(n: String): String = n
            """,
            """
            fun concrete(range: IntRange): String = range.take("user")
            fun literal(): String = (1..4).take(n = "user")
            fun numeric(): Int = (1..4).take(2)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("take")
        let choices = ast.arena.exprs.enumerated().compactMap { index, expr -> TypeID? in
            guard case let .memberCall(_, callee, _, _, _) = expr, callee == name,
                  let chosen = sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
            else { return nil }
            return sema.symbols.functionSignature(for: chosen)?.parameterTypes.first
        }
        #expect(choices.count == 3)
        #expect(choices.filter { $0 == sema.types.stringType }.count == 2)
        #expect(choices.filter { $0 == sema.types.intType }.count == 1)
    }
}
