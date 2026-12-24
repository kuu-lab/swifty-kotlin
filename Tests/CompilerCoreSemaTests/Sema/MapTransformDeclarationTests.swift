@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapTransformDeclarationTests {
    @Test
    func declaredMapEntryTransformPreservesDeclaredTypeParameters() throws {
        let context = try kirContext(from: """
        import kotlin.collections.mapKeys as keysThroughAlias

        fun keys(values: Map<out Number, String>): Map<String, String> =
            values.keysThroughAlias<Number, String, String>(transform = { entry -> entry.key.toString() })
        fun values(values: Map<out Number, String>): Map<Number, Int?> =
            values.mapValues(transform = { (key, value) -> if (key.toInt() > 0) value.length else null })
        fun safe(values: Map<Int, String>?, transform: (Map.Entry<Int, String>) -> Int): Map<Int, Int>? =
            values?.mapValues(transform = transform)
        fun Map<Int, String>.mapValues(local: String): String = local
        fun lexical(values: Map<Int, String>): String = values.mapValues(local = "user")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["mapValues", "keysThroughAlias"].contains(context.interner.resolve(name))
            default:
                return false
            }
        }
        #expect(calls.count == 4)
        for call in calls {
            let arguments: [CallArgument]
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, _, args, _), let .safeMemberCall(_, _, _, args, _):
                arguments = args
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if arguments[0].label.map(context.interner.resolve) == "local" {
                #expect(symbol.fqName.map(context.interner.resolve) == ["mapValues"])
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(symbol.fqName.dropLast().map(context.interner.resolve) == ["kotlin", "collections"])
            #expect(signature.typeParameterSymbols.count == 3)
            #expect(binding.substitutedTypeArguments.count == 3)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[0].expr))
        }
    }

    @Test
    func wrongLabelsAreRejected() throws {
        _ = try semaContext(from: """
        fun bad(values: Map<Int, String>) = values.mapValues(typo = { 1 })
        """, expecting: [.error("KSWIFTK-SEMA-0002", containing: "overload", count: 1)],
        includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func noStdlibDoesNotFabricateMapTransforms() throws {
        _ = try semaContext(from: [
            "package kotlin.collections\ninterface Map<K, V>",
            "fun missing(values: Map<Int, String>) = values.mapKeys { 1 }",
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 1)])
    }
}
