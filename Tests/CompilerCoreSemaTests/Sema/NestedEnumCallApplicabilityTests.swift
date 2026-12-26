@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedEnumCallApplicabilityTests {
    @Test(arguments: ["class", "object", "interface"])
    func enumClassifierCannotBeCalledAsBareValueOrConstructor(owner: String) throws {
        let ctx = makeContextFromSource("""
        \(owner) Outer { enum class E { A } }
        fun bad() = Outer.E()
        fun good(): Outer.E = Outer.E.A
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter { id in
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id) else { return false }
            return ctx.interner.resolve(name) == "E" && ast.arena.isExplicitCall(id)
        }
        #expect(calls.count == 1)
        let bad = try #require(calls.first)
        #expect(sema.bindings.exprType(for: bad) == sema.types.errorType)
    }

    @Test(arguments: ["class", "object"])
    func realCompanionInvokeCanBeSelectedInsteadOfEnumConstructor(owner: String) throws {
        let ctx = try semaContext(from: """
        \(owner) Outer {
            enum class E {
                A;
                companion object {
                    operator fun invoke(): String = "zero"
                    operator fun invoke(n: Int): Int = n
                }
            }
        }
        fun zero(): String = Outer.E()
        fun one(): Int = Outer.E(1)
        fun entry(): Outer.E = Outer.E.A
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            sema.bindings.isInvokeOperatorCall($0)
        }
        #expect(calls.count == 2)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let parent = try #require(sema.symbols.parentSymbol(for: chosen))
            #expect(sema.symbols.symbol(parent)?.fqName.map(ctx.interner.resolve) == ["Outer", "E", "Companion"])
        }
    }
}
