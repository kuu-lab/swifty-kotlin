@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapPutAllDeclarationTests {
    @Test
    func projectedMutableMapUsesDeclaredPairsOverloads() throws {
        let ctx = try semaContext(from: """
            fun check(input: MutableMap<in Int, in String?>, optional: MutableMap<in Int, in String?>?) {
                input.putAll(from = mapOf(1 to "one"))
                input.putAll(pairs = listOf(7 to "seven"))
                input.putAll(pairs = sequenceOf(7 to "seven"))
                optional?.putAll(pairs = arrayOf(7 to "seven"))
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "putAll"
            default:
                return false
            }
        }
        #expect(calls.count == 4)
        var selected: Set<SymbolID> = []
        var owners: Set<[String]> = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners.insert(symbol.fqName.map(ctx.interner.resolve))
            selected.insert(binding.chosenCallee)
            #expect(binding.parameterMapping == [0: 0])
        }
        #expect(selected.count == 4)
        #expect(owners == [["kotlin", "collections", "MutableMap", "putAll"], ["kotlin", "collections", "putAll"]])
    }

    @Test
    func mapDoesNotInventPutAllWithoutADeclaration() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface MutableMap<K, V>
            """,
            """
            fun check(input: MutableMap<Int, String>) { input.putAll(from = input) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
