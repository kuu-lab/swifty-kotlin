@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapCountDeclarationTests {
    @Test
    func projectedMapUsesTheDeclaredCountOverloads() throws {
        let ctx = try semaContext(from: """
            fun probe(input: Map<out Number, String?>) {
                val total: Int = input.count()
                val filtered: Int = input.count(predicate = { it.value != null })
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "count", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 2)
        var arities: Set<Int> = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "count"])
            #expect(binding.substitutedTypeArguments.count == 2)
            arities.insert(binding.parameterMapping.count)
        }
        #expect(arities == Set([0, 1]))
    }

    @Test
    func rejectsUnknownLabelAndNonBooleanPredicate() throws {
        let ctx = try semaContext(from: """
            fun probe(input: Map<Int, String>) {
                input.count(condition = { true })
                input.count(predicate = { it.value.length })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func mapWithoutDeclaredCountIsRejected() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun absent(values: Map<Int, String>) { values.count() }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

}
