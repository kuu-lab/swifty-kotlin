@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func testTimeoutAdaptsStoredSuspendReceiverValue() throws {
        let ctx = makeContextFromSource(
            """
            import kotlinx.coroutines.*

            fun main() = runBlocking {
                val bonus = 42
                val block: suspend CoroutineScope.() -> Int = { bonus }
                println(withTimeout(1000L, block))
            }
            """,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        try runToKIR(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let adapter = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("kk_coroutine_block_adapter_")
            else { return nil }
            return function
        }.first)
        let currentScope = try #require(adapter.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                  callee == ctx.interner.intern("kk_coroutine_current_scope")
            else { return nil }
            return result
        }.first)
        let invocationArguments = try #require(adapter.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  arguments.last == currentScope
            else { return nil }
            return arguments
        }.first)
        #expect(adapter.isSuspend)
        #expect(adapter.params.count == 1)
        #expect(invocationArguments.count == adapter.params.count + 1)
    }
}
