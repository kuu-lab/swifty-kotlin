@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeDropOverloadResolutionTests {
    @Test
    func usesVisibleApplicableCountOverloadsIncludingSafeCalls() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.drop(n: Int): Int = n
            """,
            """
            private fun IntRange.drop(marker: String): String = marker
            fun numeric(range: IntRange): Int = range.drop(n = 2)
            fun literal(): Int = (1..4).drop(2)
            fun nullable(range: IntRange?): Int? = range?.drop(n = 2)
            fun scoped(range: IntRange): String = range.drop(marker = "user")
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("drop")
        let choices = ast.arena.exprs.enumerated().compactMap { index, expr -> TypeID? in
            switch expr {
            case let .memberCall(_, callee, _, _, _),
                 let .safeMemberCall(_, callee, _, _, _):
                guard callee == name,
                      let chosen = sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                else { return nil }
                return sema.symbols.functionSignature(for: chosen)?.parameterTypes.first
            default:
                return nil
            }
        }
        #expect(choices.count == 4)
        #expect(choices.filter { $0 == sema.types.intType }.count == 3)
        #expect(choices.filter { $0 == sema.types.stringType }.count == 1)
    }

    @Test
    func rejectsWrongCountTypeAndLabelOnTypedAndNullableReceivers() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.drop(n: Int): Int = n
            """,
            """
            fun badType(range: IntRange, n: String) = range.drop(n)
            fun badName(range: IntRange) = range.drop(notN = 1)
            fun badSafeName(range: IntRange?) = range?.drop(notN = 1)
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-0473"),
            .error("KSWIFTK-SEMA-0002", count: 2),
        ])
    }
}
