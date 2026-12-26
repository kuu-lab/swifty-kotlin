@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionConstructorProvenanceIdentityTests {
    @Test
    func userArrayListNamesDoNotMarkSourceObjectsAsRuntimeLists() throws {
        let ctx = try kirContext(from: """
        package sample
        open class ArrayList {
            open fun iterator(): String = "ordinary-arrayList"
        }
        open class Renamed {
            open fun iterator(): String = "ordinary-renamed"
        }
        fun userArrayList(): String = ArrayList().iterator()
        fun control(): String = Renamed().iterator()
        fun ArrayList(marker: Int): Renamed = Renamed()
        fun userFactory(): String = ArrayList(7).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let ctor = try #require(sema.symbols.lookup(
            fqName: ["sample", "ArrayList", "<init>"].map(ctx.interner.intern)
        ))
        let factory = try #require(sema.symbols.lookupAll(
            fqName: ["sample", "ArrayList"].map(ctx.interner.intern)
        ).first(where: { sema.symbols.symbol($0)?.kind == .function }))
        let originalIterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "ArrayList", "iterator"].map(ctx.interner.intern)
        ))
        let renamedIterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Renamed", "iterator"].map(ctx.interner.intern)
        ))

        func checkOrdinaryCalls() throws {
            for (caller, selected, iterator) in [
                ("userArrayList", ctor, originalIterator),
                ("userFactory", factory, renamedIterator),
            ] {
                let f = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(f.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected
                })
                #expect(f.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkOrdinaryCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkOrdinaryCalls()
    }
}
