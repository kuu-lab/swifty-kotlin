@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineTimeoutDeclarationIdentityTests {
    @Test
    func ordinaryFunctionsWithTimeoutPrefixesKeepSelectedCalls() throws {
        let ctx = try kirContext(from: """
        package sample
        fun withTimeout_user(time: Int, block: suspend () -> Int): Int = time + 100
        fun withTimeoutOrNull_user(time: Int, block: suspend () -> Int): Int = time + 200
        fun ordinaryTimeout(): Int {
            val callback: suspend () -> Int = { 7 }
            return withTimeout_user(1, callback)
        }
        fun ordinaryTimeoutOrNull(): Int {
            val callback: suspend () -> Int = { 7 }
            return withTimeoutOrNull_user(2, callback)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        func checkSelectedCalls() throws {
            for (caller, target) in [
                ("ordinaryTimeout", "withTimeout_user"),
                ("ordinaryTimeoutOrNull", "withTimeoutOrNull_user"),
            ] {
                let selected = try #require(sema.symbols.lookup(
                    fqName: ["sample", target].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 2
                })
            }
        }

        try checkSelectedCalls()
        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSelectedCalls()
    }
}
