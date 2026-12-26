@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
@Suite
struct CoroutineCallExpectationIdentityTests {
    @Test
    func userCoroutineNamedFunctionsInferOrdinaryCapturingLambdas() throws {
        let ctx = try semaContext(from: """
        package sample
        fun withContext(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeout(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeoutOrNull(marker: Int, block: () -> Int): Int = marker + block()
        inline fun withContext(marker: Long, block: () -> Int): Int = marker.toInt() + block()
        fun userContext(x: Int): Int = withContext(1) { x }
        fun userTimeout(x: Int): Int = withTimeout(1) { x }
        fun userTimeoutNull(x: Int): Int = withTimeoutOrNull(1) { x }
        fun userInline(x: Int): Int = withContext(1L) { x }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["withContext", "withTimeout", "withTimeoutOrNull"].map(ctx.interner.intern))
        var checked = 0
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  names.contains(name), args.count == 2
            else { continue }
            let selected = try #require(sema.bindings.callBindings[id]?.chosenCallee)
            #expect(sema.symbols.symbol(selected)?.fqName == [ctx.interner.intern("sample"), name])
            let lambdaType = try #require(sema.bindings.exprTypes[args[1].expr])
            guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
                Issue.record("Expected ordinary lambda")
                continue
            }
            #expect(!function.isSuspend)
            #expect(function.receiver == nil)
            #expect(function.returnType == sema.types.intType)
            checked += 1
        }
        #expect(checked == 4)
    }

}
