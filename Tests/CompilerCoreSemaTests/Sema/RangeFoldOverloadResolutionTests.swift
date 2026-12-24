@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeFoldOverloadResolutionTests {
    @Test
    func bindsOutOfOrderNamedFoldByDeclaredSlots() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.fold(initial: String, operation: (String, Int) -> String): String = initial
            """,
            """
            fun foldRange(range: IntRange): String =
                range.fold(operation = { acc: String, item: Int -> acc }, initial = "start")
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fold = ctx.interner.intern("fold")
        let call = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, name, _, _, _) = ast.arena.exprs[$0] { return name == fold }
            return false
        })
        let id = ExprID(rawValue: Int32(call))
        let binding = try #require(sema.bindings.callBinding(for: id))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 1, 1: 0])
        #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
    }
}
