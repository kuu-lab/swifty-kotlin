@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LexicalCallableReceiverApplicabilityTests {
    @Test(arguments: [
        """
        fun bad(): Int {
            val f: (String) -> Int = { 1 }
            return "x".f()
        }
        """,
        """
        fun bad(g: (String, Int) -> Int): Int = "x".g(7)
        """,
    ])
    func aRegularFunctionValueIsNotAnExtensionCallable(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let id = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr($0) else { return false }
            return ["f", "g"].contains(ctx.interner.resolve(name))
        })
        #expect(sema.bindings.callableValueCalls[id] == nil)
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
    }

    @Test
    func declaredReceiverFunctionValuesUseOrdinaryExtensionCallableResolution() throws {
        let ctx = try semaContext(from: """
        typealias ReceiverFn = String.(Int) -> Int
        fun ordinary(f: (String, Int) -> Int): Int = f("a", 1)
        fun local(): Int { val f: String.() -> Int = { 1 }; return "x".f() }
        fun alias(f: ReceiverFn): Int = "x".f(3)
        fun <T> generic(x: T, f: T.() -> Int): Int = x.f()
        fun safe(x: String?, f: String.() -> Int): Int? = x?.f()
        fun refFn(x: String): Int = 2
        fun adapted(): Int { val f: String.() -> Int = ::refFn; return "x".f() }
        fun nullableReceiver(x: String?, f: String?.() -> Int): Int = x.f()
        fun two(f: String.(Int) -> Int): Int = "x".f(5)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callableValueCalls.values.filter { $0.extensionCallableExpr != nil }
        #expect(bindings.count == 7)
        for binding in bindings {
            guard case let .functionType(function) = sema.types.kind(of: binding.functionType) else {
                Issue.record("Expected receiver function type")
                continue
            }
            #expect(function.receiver != nil)
        }
    }
}
