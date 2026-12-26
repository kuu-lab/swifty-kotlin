@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NullableIteratorDeclarationIdentityTests {
    @Test
    func nullableSourceIteratorExtensionsSurviveCollectionRewriting() throws {
        let ctx = try kirContext(from: """
        package sample
        fun List<Int>?.iterator(): String = "user-list"
        fun List<Int>?.listIterator(): String = "user-listIterator"
        fun directIterator(xs: List<Int>?): String = xs.iterator()
        fun directListIterator(xs: List<Int>?): String = xs.listIterator()
        fun controlIterator(xs: List<Int>): Iterator<Int> = xs.iterator()
        fun safeIterator(xs: List<Int>?): Iterator<Int>? = xs?.iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        func checkSelectedCalls() throws {
            for (caller, target) in [
                ("directIterator", "iterator"), ("directListIterator", "listIterator"),
            ] {
                let selected = try #require(sema.symbols.lookup(
                    fqName: ["sample", target].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 1
                })
            }
        }

        try checkSelectedCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSelectedCalls()
    }
}
