@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineContextDeclarationIdentityTests {
    @Test
    func selectedOrdinaryMembersNamedWithContextKeepTheirReceiverAndCallback() throws {
        let ctx = try kirContext(from: """
        package sample
        class Owner {
            fun withContext(callback: suspend () -> Int): Int = 123
        }
        fun ordinaryWithContext(owner: Owner): Int {
            val callback: suspend () -> Int = { 7 }
            return owner.withContext(callback)
        }
        class ExtensionOwner
        fun ExtensionOwner.withContext(callback: suspend () -> Int): Int = 456
        fun ordinaryWithContextExtension(owner: ExtensionOwner): Int {
            val callback: suspend () -> Int = { 7 }
            return owner.withContext(callback)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        func checkSelectedCalls() throws {
            for (caller, fqName) in [
                ("ordinaryWithContext", ["sample", "Owner", "withContext"]),
                ("ordinaryWithContextExtension", ["sample", "withContext"]),
            ] {
                let selected = try #require(sema.symbols.lookup(fqName: fqName.map(ctx.interner.intern)))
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
