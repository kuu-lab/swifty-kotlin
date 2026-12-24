@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct ZipIterableProjectionTests {
    @Test
    func usesDeclaredIterableElementInsteadOfSubtypeGenericSlot() throws {
        let ctx = try semaContext(from: """
        class FixedItems<Marker> : Iterable<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "s").iterator()
        }

        fun transform(items: List<Int>, rhs: FixedItems<Boolean>): List<Int> =
            items.zip(rhs) { left, right -> left + (right?.length ?: 0) }

        fun pairs(items: List<Int>, rhs: FixedItems<Boolean>): List<Pair<Int, String?>> =
            items.zip(rhs)

        fun arrayControl(items: List<Int>, rhs: Array<String>): List<Int> =
            items.zip(rhs) { left, right -> left + right.length }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ids = memberCallExprIDs(
            named: "zip",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 3)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }

    @Test
    func zipTransformWithoutADeclarationIsUnresolved() throws {
        let ctx = try semaContext(from: """
        fun zipWithoutStdlib(left: List<Int>, right: List<String>): List<Int> =
            left.zip(right) { a, b -> a }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = memberCallExprIDs(
            named: "zip",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        let id = try #require(ids.first)
        #expect(ids.count == 1)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
        #expect(sema.bindings.callBinding(for: id) == nil)
    }
}
