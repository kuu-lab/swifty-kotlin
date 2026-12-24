@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapFilterDestinationDeclarationTests {
    @Test
    func mapFiltersBindRealSignatureWithReorderedLabelsAndNestedDestination() throws {
        let ctx = try semaContext(from: """
            fun filter(input: Map<out Number, String?>, destination: MutableMap<Any, String?>) {
                val keep: MutableMap<Any, String?> = input.filterTo(
                    predicate = { it.value != null }, destination = destination
                )
                val excluded = input.filterNotTo(mutableMapOf()) { it.value != null }
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, mapping) in [("filterTo", [0: 1, 1: 0]), ("filterNotTo", [0: 0, 1: 1])] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
            #expect(binding.parameterMapping == mapping)
            #expect(binding.substitutedTypeArguments.count == 3)
        }
    }

    @Test
    func incompatibleMapDestinationIsRejectedBeforeLowering() throws {
        let ctx = try semaContext(from: """
            fun filter(input: Map<Int, String>, destination: MutableMap<Int, Int>) {
                input.filterTo(destination) { true }
                input.filterNotTo(destination = destination, predicate = { false })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["filterTo", "filterNotTo"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }
}
