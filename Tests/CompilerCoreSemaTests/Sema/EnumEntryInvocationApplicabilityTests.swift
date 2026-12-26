@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EnumEntryInvocationApplicabilityTests {
    @Test
    func explicitEnumEntryCallRequiresOperatorInvoke() throws {
        let ctx = makeContextFromSource("""
        enum class E { A }
        fun bad() = E.A()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let id = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr($0) else { return false }
            return ctx.interner.resolve(name) == "A" && ast.arena.isExplicitCall($0)
        })
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
    }

    @Test
    func actualEnumEntryOperatorInvokeAndBareEntryRemainValid() throws {
        let ctx = try semaContext(from: """
        enum class E { A; operator fun invoke(): String = "invoke" }
        fun call(): String = E.A()
        fun bare(): E = E.A
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let chosen = try #require(ctx.symbol("E.invoke"))
        #expect(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.contains {
            sema.bindings.isInvokeOperatorCall($0) && sema.bindings.callBinding(for: $0)?.chosenCallee == chosen
        })
    }
}
