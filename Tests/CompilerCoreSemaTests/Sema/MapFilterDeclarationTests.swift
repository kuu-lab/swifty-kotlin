@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapFilterDeclarationTests {
    @Test
    func projectedNullableMapUsesDeclaredEntryPredicate() throws {
        let ctx = try semaContext(from: """
            fun check(input: Map<out Number, String?>, nullable: Map<Number, String?>?) {
                val a: Map<Number, String?> = input.filter(predicate = { it.key.toInt() > 0 })
                val b: Map<Number, String?>? = nullable?.filter(predicate = { it.value == null })
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "filter"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "filter"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func mapDoesNotInventFilterWithoutItsExtension() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) { input.filter(predicate = { value: Int -> value > 0 }) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
