@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedSingletonCallApplicabilityTests {
    @Test
    func bareNestedSingletonDoesNotImplyZeroArgumentInvoke() throws {
        let ctx = makeContextFromSource("""
        object Outer { object Nested }
        fun bad() = Outer.Nested()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError, "An object value is not a constructor call")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first { id in
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id) else { return false }
            return ctx.interner.resolve(name) == "Nested" && ast.arena.isExplicitCall(id)
        })
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
    }

    @Test
    func explicitOperatorInvokeAndBareSingletonAccessRemainAvailable() throws {
        let ctx = try semaContext(from: """
        object Outer { object Nested { operator fun invoke(): String = "nested" } }
        fun call(): String = Outer.Nested()
        fun value(): Outer.Nested = Outer.Nested
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let called = try #require(ctx.symbol("Outer.Nested.invoke"))
        let ids = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }
        #expect(ids.contains { sema.bindings.callBinding(for: $0)?.chosenCallee == called
            && sema.bindings.isInvokeOperatorCall($0) })
    }
}
