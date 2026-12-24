@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapContainsKeyDeclarationTests {
    @Test
    func mapsPreserveNamedKeyAndNullableReceiver() throws {
        let ctx = try semaContext(from: """
            fun check(input: Map<Number, String?>, optional: Map<Number, String?>?) {
                val a: Boolean = input.containsKey(key = 7)
                val b: Boolean? = optional?.containsKey(key = 7)
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "containsKey"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Map", "containsKey"])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func mapDoesNotInventContainsKeyWithoutADeclaration() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) { input.containsKey(key = 7) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
