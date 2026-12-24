@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapDeclarationIdentityTests {
    @Test(arguments: ["", "package shadows\n"])
    func unrelatedMapCannotSupplyCollectionOperations(packageDeclaration: String) throws {
        _ = try semaContext(from: packageDeclaration + """
        class Map<K,V>
        fun invalidFilter(x: Map<String, Int>) = x.filter { true }
        fun invalidFlatMap(x: Map<String, Int>) = x.flatMap { listOf(1) }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "filter", atLeast: true),
                         .error("KSWIFTK-SEMA-0024", containing: "flatMap", atLeast: true)],
            includeStdlib: true)
    }

    @Test func bareNamesakeDoesNotEnableFilterFallback() throws {
        _ = try semaContext(from: """
        package shadows
        class Map<K,V>
        fun invalidFilter(x: Map<String, Int>) = x.filter { true }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "filter", atLeast: true)],
            includeStdlib: false)
    }

    @Test func ordinaryUserMembersAndCanonicalMapExtensionsRetainTheirOwners() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Map<K,V> {
            fun filter(pred: (Int) -> Boolean): String = if (pred(3)) "own" else "bad"
            fun flatMap(f: (Int) -> List<Int>): List<Int> = f(5)
        }
        fun own(x: Map<String,Int>): String = x.filter { it > 1 }
        fun ownFlat(x: Map<String,Int>): List<Int> = x.flatMap { listOf(it + 2) }
        fun canonical(x: kotlin.collections.Map<String,Int>) = x.filter { it.value > 1 }
        fun canonicalFlat(x: kotlin.collections.Map<String,Int>) = x.flatMap { listOf(it.value + 2) }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var owners: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["filter", "flatMap"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners.insert(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(owners == ["shadows.Map.filter", "shadows.Map.flatMap",
                           "kotlin.collections.filter", "kotlin.collections.flatMap"])
    }
}
