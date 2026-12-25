@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapGetOrElseDeclarationTests {
    @Test
    func mapsPreserveNullableValueAndNamedKey() throws {
        let ctx = try semaContext(from: """
            fun check(input: Map<Number, String?>, optional: Map<Number, String?>?) {
                val a: String? = input.getOrElse(defaultValue = { "fallback" }, key = 7)
                val b: String? = optional?.getOrElse(defaultValue = { "fallback" }, key = 7)
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "getOrElse"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "getOrElse"])
            #expect(binding.parameterMapping == [0: 1, 1: 0])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func mapDoesNotInventGetOrElseWithoutItsExtension() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) { input.getOrElse(defaultValue = { "fallback" }, key = 7) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
