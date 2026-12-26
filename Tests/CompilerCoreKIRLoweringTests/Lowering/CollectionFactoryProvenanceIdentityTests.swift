@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFactoryProvenanceIdentityTests {
    @Test
    func ordinaryFactoryNamesDoNotTagUserObjectsAsRuntimeCollections() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Fake {
            open fun iterator(): String = "ordinary"
        }
        fun listOf(value: Int): Fake = Fake()
        fun mutableListOf(value: Int): Fake = Fake()
        fun arrayListOf(value: Int): Fake = Fake()
        fun emptyList(): Fake = Fake()
        fun setOf(value: Int): Fake = Fake()
        fun mutableSetOf(value: Int): Fake = Fake()
        fun renamedFactory(value: Int): Fake = Fake()
        fun userList(): String = listOf(7).iterator()
        fun userMutableList(): String = mutableListOf(7).iterator()
        fun userArrayList(): String = arrayListOf(7).iterator()
        fun userEmptyList(): String = emptyList().iterator()
        fun userSet(): String = setOf(7).iterator()
        fun userMutableSet(): String = mutableSetOf(7).iterator()
        fun control(): String = renamedFactory(7).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userList", "listOf"), ("userMutableList", "mutableListOf"),
            ("userArrayList", "arrayListOf"), ("userEmptyList", "emptyList"),
            ("userSet", "setOf"), ("userMutableSet", "mutableSetOf"),
            ("control", "renamedFactory"),
        ]

        func checkSourceCalls() throws {
            for (name, factory) in cases {
                let selectedFactory = try #require(sema.symbols.lookup(
                    fqName: ["sample", factory].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selectedFactory
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkSourceCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSourceCalls()
    }
}
