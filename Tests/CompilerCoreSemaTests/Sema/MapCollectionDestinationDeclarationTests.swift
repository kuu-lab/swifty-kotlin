@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapCollectionDestinationDeclarationTests {
    @Test
    func mapTransformsBindReorderedArgumentsAndInferDestination() throws {
        let ctx = try semaContext(from: """
            fun transform(input: Map<out Number, String?>, destination: MutableList<Any?>) {
                val result: MutableList<Any?> =
                    input.mapTo(transform = { it.value?.length }, destination = destination)
                val nonNull = input.mapNotNullTo(mutableListOf()) { it.value?.length }
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, mapping) in [("mapTo", [0: 1, 1: 0]), ("mapNotNullTo", [0: 0, 1: 1])] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
            #expect(binding.parameterMapping == mapping)
            #expect(binding.substitutedTypeArguments.count == 4)
        }
    }

    @Test
    func inappropriateDestinationElementTypeDoesNotBind() throws {
        let ctx = try semaContext(from: """
            fun transform(input: Map<Int, String?>, destination: MutableList<String>) {
                input.mapTo(destination) { it.value?.length }
                input.mapNotNullTo(destination = destination, transform = { it.value?.length })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["mapTo", "mapNotNullTo"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }
}
