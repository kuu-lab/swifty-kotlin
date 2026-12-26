@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapAsIterableDeclarationTests {
    @Test
    func projectedMapAndSafeCallUseDeclaredIterableResult() throws {
        let ctx = try semaContext(from: """
            fun projected(input: Map<out Number, String?>): Iterable<Map.Entry<Number, String?>> =
                input.asIterable()
            fun nullable(input: Map<out Number, String?>?): Iterable<Map.Entry<Number, String?>>? =
                input?.asIterable()
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "asIterable"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "asIterable"])
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(binding.parameterMapping.isEmpty)
        }
    }

    @Test
    func mapDoesNotInventAnAsIterableExtensionWithoutStdlib() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) {
                input.asIterable()
            }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}

@Suite
struct MapAsSequenceDeclarationTests {
    @Test
    func projectedMapAndSafeCallUseDeclaredSequenceResult() throws {
        let ctx = try semaContext(from: """
            fun projected(input: Map<out Number, String?>): Sequence<Map.Entry<Number, String?>> =
                input.asSequence()
            fun nullable(input: Map<out Number, String?>?): Sequence<Map.Entry<Number, String?>>? =
                input?.asSequence()
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "asSequence"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "asSequence"])
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(binding.parameterMapping.isEmpty)
        }
    }

    @Test
    func mapDoesNotInventAnAsSequenceExtensionWithoutStdlib() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) {
                input.asSequence()
            }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
