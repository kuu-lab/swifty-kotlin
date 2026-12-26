@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SortedMapFactoryProvenanceIdentityTests {
    @Test
    func selectedUserSortedMapFactoriesDoNotPoisonChainedMethodResults() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Result {
            open fun iterator(): String = "ordinary-result"
        }
        open class Fake {
            open fun toList(): Result = Result()
        }
        fun TreeMap(marker: Int): Fake = Fake()
        fun sortedMapOf(marker: Int): Fake = Fake()
        fun renamed(marker: Int): Fake = Fake()
        fun userTree(): String = TreeMap(1).toList().iterator()
        fun userSorted(): String = sortedMapOf(2).toList().iterator()
        fun control(): String = renamed(3).toList().iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let toList = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "toList"].map(ctx.interner.intern)
        ))
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Result", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userTree", "TreeMap"), ("userSorted", "sortedMapOf"),
            ("control", "renamed"),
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
