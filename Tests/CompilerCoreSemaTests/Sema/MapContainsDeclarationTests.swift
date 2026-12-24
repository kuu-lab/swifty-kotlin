@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapContainsDeclarationTests {
    @Test
    func projectedAndNullableMapContainsUsesItsNamedParameter() throws {
        let ctx = try semaContext(from: """
            fun projected(input: Map<out Number, String?>): Boolean = input.contains(key = 2)
            fun nullable(input: Map<Number?, String?>?): Boolean? = input?.contains(key = null)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "contains"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "contains"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func rejectsIncorrectKeyTypeAndLabel() throws {
        let ctx = try semaContext(from: """
            fun invalid(input: Map<Int, String>) {
                input.contains(key = "wrong")
                input.contains(value = 2)
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func mapDoesNotInventContainsWithoutItsExtension() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) {
                input.contains(2)
            }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
