@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionOperationProvenanceIdentityTests {
    @Test
    func selectedOrdinaryNominalResultDoesNotAcquireCollectionProvenance() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Fake {
            open fun iterator(): String = "ordinary-fake"
        }
        fun map(xs: List<Int>): Fake = Fake()
        fun filter(xs: List<Int>): Fake = Fake()
        fun take(xs: List<Int>): Fake = Fake()
        fun renamed(xs: List<Int>): Fake = Fake()
        fun userMap(xs: List<Int>): String = map(xs).iterator()
        fun userFilter(xs: List<Int>): String = filter(xs).iterator()
        fun userTake(xs: List<Int>): String = take(xs).iterator()
        fun control(xs: List<Int>): String = renamed(xs).iterator()
        fun List<Int>?.take(marker: Int): Fake = Fake()
        fun userExt(xs: List<Int>?): String = xs.take(7).iterator()
        fun drop(xs: List<Int>): Fake = Fake()
        fun reversed(xs: List<Int>): Fake = Fake()
        fun distinct(xs: List<Int>): Fake = Fake()
        fun userDrop(xs: List<Int>): String = drop(xs).iterator()
        fun userReversed(xs: List<Int>): String = reversed(xs).iterator()
        fun userDistinct(xs: List<Int>): String = distinct(xs).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userTake", "take"), ("userExt", "take"),
            ("userDrop", "drop"), ("userReversed", "reversed"), ("userDistinct", "distinct"),
            ("userMap", "map"), ("userFilter", "filter"), ("control", "renamed"),
        ]

        func selectedOperation(in name: String, operation: String) throws -> SymbolID {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let candidates = function.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol, sema.symbols.symbol(symbol)?.fqName
                          == ["sample", operation].map(ctx.interner.intern)
                else { return nil }
                return symbol
            }
            let selected = try #require(candidates.first)
            #expect(function.body.contains { instruction in
                guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                return symbol == iterator && args.isEmpty
            })
            return selected
        }

        let before = try cases.map { try selectedOperation(in: $0.0, operation: $0.1) }
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let after = try cases.map { try selectedOperation(in: $0.0, operation: $0.1) }
        #expect(after == before)
    }
}
