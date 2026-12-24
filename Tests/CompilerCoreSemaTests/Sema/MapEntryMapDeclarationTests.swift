@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapEntryMapDeclarationTests {
    @Test
    func mapReceiverBindsDeclaredEntryCallbackWithoutChangingOtherReceivers() throws {
        let context = try kirContext(from: """
        import kotlin.collections.map as entriesThroughAlias
        import kotlin.collections.map

        fun projected(values: Map<out Number, String?>): List<Int?> =
            values.map(transform = { (key, value) -> if (key.toInt() > 0) value?.length else null })
        fun aliased(values: Map<out Number, String?>): List<String> =
            values.entriesThroughAlias<Number, String?, String>(transform = { it.key.toString() })
        fun safe(values: Map<Int, String>?): List<String>? =
            values?.map(transform = { it.value })

        fun Map<Int, String>.map(label: String): String = label
        fun lexical(values: Map<Int, String>): String = values.map(label = "user")
        fun list(values: List<Int>): List<String> = values.map { it.toString() }
        fun iterable(values: Iterable<Int>): List<String> = values.map { it.toString() }
        fun sequence(values: Sequence<Int>): Sequence<String> = values.map { it.toString() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let map = try #require(context.symbol("kotlin.collections.Map"))
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["map", "entriesThroughAlias"].contains(context.interner.resolve(name))
            default:
                return false
            }
        }
        #expect(calls.count == 7)
        var mapCalls = 0
        for call in calls {
            let arguments: [CallArgument]
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, _, args, _), let .safeMemberCall(_, _, _, args, _):
                arguments = args
            default:
                continue
            }
            guard let label = arguments[0].label.map(context.interner.resolve) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if label == "label" {
                #expect(symbol.fqName.map(context.interner.resolve) == ["map"])
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominalReceiver) = sema.types.kind(of: receiver) else {
                Issue.record("Expected declared Map receiver"); continue
            }
            #expect(nominalReceiver.classSymbol == map)
            #expect(signature.typeParameterSymbols.count == 3)
            #expect(binding.substitutedTypeArguments.count == 3)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[0].expr))
            mapCalls += 1
        }
        #expect(mapCalls == 3)
    }

    @Test
    func wrongMapLabelIsRejected() throws {
        _ = try semaContext(from: """
        fun invalid(values: Map<Int, String>) = values.map(typo = { 1 })
        """, expecting: [.error("KSWIFTK-SEMA-0002", containing: "overload", count: 1)],
        includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func noStdlibDoesNotFabricateMapMap() throws {
        _ = try semaContext(from: [
            "package kotlin.collections\ninterface Map<K, V>",
            "fun missing(values: Map<Int, String>) = values.map { 1 }",
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 1)])
    }
}
