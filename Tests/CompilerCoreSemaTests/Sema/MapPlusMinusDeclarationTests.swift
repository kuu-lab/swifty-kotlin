@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapMinusDeclarationTests {
    @Test
    func resolvesOrdinaryProjectedMapOverloads() throws {
        let ctx = try semaContext(from: """
            fun check(source: Map<out Number, String?>, optional: Map<out Number, String?>?) {
                val a: Map<Number, String?> = source.minus(key = 7)
                val b: Map<Number, String?> = source.minus(keys = listOf<Number>(7))
                val c: Map<Number, String?> = source.minus(keys = arrayOf<Number>(7))
                val d: Map<Number, String?>? = optional?.minus(keys = sequenceOf<Number>(7))
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "minus"
            default:
                return false
            }
        }
        #expect(calls.count == 4)
        var unique: Set<SymbolID> = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "minus"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments.count == 2)
            unique.insert(binding.chosenCallee)
        }
        #expect(unique.count == 4)
    }

    @Test
    func mapDoesNotInventMinusWithoutItsExtension() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) { input.minus(key = 2) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}

@Suite
struct MapPlusDeclarationTests {
    @Test
    func resolvesOrdinaryProjectedMapOverloads() throws {
        let ctx = try semaContext(from: """
            fun check(source: Map<out Number, String?>, optional: Map<out Number, String?>?) {
                val a: Map<Number, String?> = source.plus(pair = 7 to "seven")
                val e: Map<Number, String?> = source.plus(map = mapOf<Number, String?>(7 to null))
                val b: Map<Number, String?> = source.plus(pairs = listOf(7 to "seven"))
                val c: Map<Number, String?> = source.plus(pairs = arrayOf<Pair<Number, String?>>(7 to "seven"))
                val d: Map<Number, String?>? = optional?.plus(pairs = sequenceOf(7 to "seven"))
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "plus"
            default:
                return false
            }
        }
        #expect(calls.count == 5)
        var unique: Set<SymbolID> = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "plus"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments.count == 2)
            unique.insert(binding.chosenCallee)
        }
        #expect(unique.count == 5)
    }

    @Test
    func mapDoesNotInventPlusWithoutItsExtension() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>, arg: Pair<Int, String>) { input.plus(pair = arg) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
