@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MapFactoryProvenanceIdentityTests {
    @Test
    func ordinaryMapFactoryNamesDoNotPoisonChainedUserMethodResults() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Result {
            open fun iterator(): String = "ordinary-result"
        }
        open class Fake {
            open fun toList(): Result = Result()
        }
        fun mapOf(marker: Int): Fake = Fake()
        fun mutableMapOf(marker: Int): Fake = Fake()
        fun otherFactory(marker: Int): Fake = Fake()
        fun userMap(): String = mapOf(1).toList().iterator()
        fun userMutableMap(): String = mutableMapOf(2).toList().iterator()
        fun control(): String = otherFactory(3).toList().iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Result", "iterator"].map(ctx.interner.intern)
        ))
        let toList = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "toList"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userMap", "mapOf"), ("userMutableMap", "mutableMapOf"),
            ("control", "otherFactory"),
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
                    return symbol == toList && args.isEmpty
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
