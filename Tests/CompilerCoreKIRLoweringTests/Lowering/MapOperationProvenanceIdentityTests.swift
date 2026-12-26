@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MapOperationProvenanceIdentityTests {
    @Test
    func selectedOrdinaryNominalResultDoesNotAcquireMapProvenance() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Result {
            open fun iterator(): String = "ordinary-result"
        }
        open class Fake {
            open fun toList(): Result = Result()
        }
        fun groupBy(xs: List<Int>): Fake = Fake()
        fun associateBy(xs: List<Int>): Fake = Fake()
        fun associateWith(xs: List<Int>): Fake = Fake()
        fun associate(xs: List<Int>): Fake = Fake()
        fun renamed(xs: List<Int>): Fake = Fake()
        fun userGroup(xs: List<Int>): String = groupBy(xs).toList().iterator()
        fun userAssociateBy(xs: List<Int>): String = associateBy(xs).toList().iterator()
        fun userAssociateWith(xs: List<Int>): String = associateWith(xs).toList().iterator()
        fun userAssociate(xs: List<Int>): String = associate(xs).toList().iterator()
        fun control(xs: List<Int>): String = renamed(xs).toList().iterator()
        fun List<Int>?.groupBy(marker: Int): Fake = Fake()
        fun userExt(xs: List<Int>?): String = xs.groupBy(7).toList().iterator()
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
            ("userGroup", "groupBy"), ("userExt", "groupBy"),
            ("userAssociateBy", "associateBy"), ("userAssociateWith", "associateWith"),
            ("userAssociate", "associate"), ("control", "renamed"),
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
                return symbol == toList && args.isEmpty
            })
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
