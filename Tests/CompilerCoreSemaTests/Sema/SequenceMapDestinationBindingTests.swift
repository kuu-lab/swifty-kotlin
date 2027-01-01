@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceMapDestinationBindingTests {
    @Test
    func mapVariantsPreserveTheStringListAndInferTheirTransforms() throws {
        let fixture = try CollectionCallFixture("""
            fun main() {
                val seq: Sequence<Int> = sequenceOf(1, 2, 3, 4)

                val mapDest = mutableListOf<String>()
                val mapped: MutableList<String> = seq.mapTo(mapDest) { it.toString() }

                val mapNotNullDest = mutableListOf<String>()
                val mappedNotNull: MutableList<String> = seq.mapNotNullTo(mapNotNullDest) {
                    if (it % 2 == 0) it.toString() else null
                }

                val mapIndexedDest = mutableListOf<String>()
                val mappedIndexed: MutableList<String> = seq.mapIndexedTo(mapIndexedDest) { index, value ->
                    index.toString() + ":" + value.toString()
                }

                val mapIndexedNotNullDest = mutableListOf<String>()
                val mappedIndexedNotNull: MutableList<String> = seq.mapIndexedNotNullTo(mapIndexedNotNullDest) { index, value ->
                    if (index % 2 == 0) index.toString() + ":" + value.toString() else null
                }

                println(mapped)
                println(mappedNotNull)
                println(mappedIndexed)
                println(mappedIndexedNotNull)
            }
            """)
        let sema = fixture.sema
        let types = sema.types
        let interner = fixture.ctx.interner
        let int = types.intType
        let string = types.stringType
        let sequence = try fixture.nominal("kotlin.sequences.Sequence", [.invariant(int)])
        let destination = try fixture.nominal("kotlin.collections.MutableList", [.invariant(string)])
        let source = try fixture.local("seq")
        _ = try fixture.checkCall(
            source.initializer, to: "kotlin.sequences.sequenceOf", typeArguments: [int],
            mapping: [0: 0, 1: 0, 2: 0, 3: 0], result: sequence
        )
        for (method, target, result, indexed, nullable) in [
            ("mapTo", "mapDest", "mapped", false, false),
            ("mapNotNullTo", "mapNotNullDest", "mappedNotNull", false, true),
            ("mapIndexedTo", "mapIndexedDest", "mappedIndexed", true, false),
            ("mapIndexedNotNullTo", "mapIndexedNotNullDest", "mappedIndexedNotNull", true, true),
        ] {
            let local = try fixture.local(target)
            _ = try fixture.checkCall(
                local.initializer, to: "kotlin.collections.mutableListOf", typeArguments: [string], mapping: [:], result: destination
            )
            let call = try fixture.memberCall(method)
            let initializer = try fixture.initializer(result)
            #expect(call.id == initializer)
            try #require(call.arguments.count == 2)
            #expect(sema.bindings.identifierSymbol(for: call.receiver) == source.symbol)
            #expect(sema.bindings.identifierSymbol(for: call.arguments[0]) == local.symbol)
            #expect(sema.bindings.exprType(for: call.receiver) == sequence)
            #expect(sema.bindings.exprType(for: call.arguments[0]) == destination)
            let signature = try fixture.checkCall(
                call.id, to: "kotlin.sequences." + method, typeArguments: [int, string, destination],
                mapping: [0: 0, 1: 1], result: destination
            )
            let parameters = fixture.typeParameters(of: signature)
            try #require(parameters.count == 3)
            let (element, mapped, collection) = (parameters[0], parameters[1], parameters[2])
            let input = try fixture.nominal("kotlin.sequences.Sequence", [.invariant(element)])
            let bound = try fixture.nominal("kotlin.collections.MutableCollection", [.in(mapped)])
            let transform = fixture.function(
                indexed ? [int, element] : [element], returning: nullable ? types.makeNullable(mapped) : mapped
            )
            #expect(signature.receiverType == input)
            #expect(signature.parameterTypes == [collection, transform])
            #expect(signature.returnType == collection)
            try #require(signature.typeParameterUpperBounds.count == 3)
            #expect(signature.typeParameterUpperBounds[1] == (nullable ? types.anyType : nil))
            #expect(signature.typeParameterUpperBounds[2] == bound)
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(labels.map(interner.resolve) == ["destination", "transform"])

            let lambda = call.arguments[1]
            let output = nullable ? types.makeNullable(string) : string
            let inferred = fixture.function(indexed ? [int, int] : [int], returning: output)
            #expect(sema.bindings.exprType(for: lambda) == inferred)
            guard case let .lambdaLiteral(names, body, label, _) = fixture.ast.arena.expr(lambda) else {
                Issue.record("Missing transform for \(method)")
                continue
            }
            #expect(label.map(interner.resolve) == method)
            #expect(names.map(interner.resolve) == (indexed ? ["index", "value"] : []))
            #expect(sema.bindings.exprType(for: body) == output)
        }
    }
}
