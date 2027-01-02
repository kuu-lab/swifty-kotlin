@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceFilterDestinationBindingTests {
    @Test
    func filtersSelectPredicateNullableAndReifiedSignatures() throws {
        let fixture = try CollectionCallFixture("""
            fun main() {
                val values = sequenceOf(1, 2, 3, 4)

                val filterDestination = mutableListOf(99)
                values.filterTo(filterDestination) { it % 2 == 0 }

                val filterNotDestination = mutableListOf(99)
                values.filterNotTo(filterNotDestination) { it % 2 == 0 }

                val indexedDestination = mutableListOf(99)
                values.filterIndexedTo(indexedDestination) { index, value -> index % 2 == 0 || value == 4 }

                val nullableValues = sequenceOf<Int?>(1, null, 2, null)
                val notNullDestination = mutableListOf(99)
                nullableValues.filterNotNullTo(notNullDestination)

                val mixed: Sequence<Any?> = sequenceOf(1, "two", 3, null)
                mixed.filterIsInstance<Int>().toList()

                val instanceDestination = mutableListOf(0)
                mixed.filterIsInstanceTo<Int, MutableList<Int>>(instanceDestination)
            }
            """)
        let sema = fixture.sema
        let types = sema.types
        let int = types.intType
        let sequenceName = "kotlin.sequences.Sequence"
        let sequence = try fixture.nominal(sequenceName, [.invariant(int)])
        let nullable = try fixture.nominal(sequenceName, [.invariant(types.makeNullable(int))])
        let mixed = try fixture.nominal(sequenceName, [.invariant(types.nullableAnyType)])
        let star = try fixture.nominal(sequenceName, [.star])
        let destination = try fixture.nominal("kotlin.collections.MutableList", [.invariant(int)])
        let interner = fixture.ctx.interner
        for (method, source, target, input) in [
            ("filterTo", "values", "filterDestination", sequence),
            ("filterNotTo", "values", "filterNotDestination", sequence),
            ("filterIndexedTo", "values", "indexedDestination", sequence),
            ("filterNotNullTo", "nullableValues", "notNullDestination", nullable),
            ("filterIsInstanceTo", "mixed", "instanceDestination", mixed),
        ] {
            let call = try fixture.memberCall(method)
            let indexed = method == "filterIndexedTo"
            let notNull = method == "filterNotNullTo"
            let reified = method == "filterIsInstanceTo"
            let hasPredicate = !notNull && !reified
            let receiver = try fixture.local(source)
            let local = try fixture.local(target)
            try #require(call.arguments.count == (hasPredicate ? 2 : 1))
            #expect(sema.bindings.identifierSymbol(for: call.receiver) == receiver.symbol)
            #expect(sema.bindings.identifierSymbol(for: call.arguments[0]) == local.symbol)
            #expect(sema.bindings.exprType(for: call.receiver) == input)
            #expect(sema.bindings.exprType(for: call.arguments[0]) == destination)
            _ = try fixture.checkCall(
                local.initializer, to: "kotlin.collections.mutableListOf", typeArguments: [int], mapping: [0: 0], result: destination
            )
            let signature = try fixture.checkCall(
                call.id, to: "kotlin.sequences." + method, typeArguments: notNull ? [destination, int] : [int, destination],
                mapping: hasPredicate ? [0: 0, 1: 1] : [0: 0], result: destination
            )
            let parameters = fixture.typeParameters(of: signature)
            try #require(parameters.count == 2)
            try #require(signature.typeParameterUpperBounds.count == 2)
            let element = parameters[notNull ? 1 : 0]
            let collection = parameters[notNull ? 0 : 1]
            let bound = try fixture.nominal("kotlin.collections.MutableCollection", [.in(element)])
            let inputElement = notNull ? types.makeNullable(element) : element
            let declaredInput = try reified ? star : fixture.nominal(sequenceName, [.invariant(inputElement)])
            #expect(signature.receiverType == declaredInput)
            #expect(signature.typeParameterUpperBounds[notNull ? 0 : 1] == bound)
            if notNull { #expect(signature.typeParameterUpperBounds[1] == types.anyType) }
            #expect(signature.reifiedTypeParameterIndices == (reified ? [0] : []))
            #expect(signature.returnType == collection)
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(labels.map(interner.resolve) == (hasPredicate ? ["destination", "predicate"] : ["destination"]))
            guard hasPredicate else {
                #expect(signature.parameterTypes == [collection])
                continue
            }
            let predicate = fixture.function(indexed ? [int, element] : [element], returning: types.booleanType)
            #expect(signature.parameterTypes == [collection, predicate])
            let lambda = call.arguments[1]
            let inferred = fixture.function(indexed ? [int, int] : [int], returning: types.booleanType)
            #expect(sema.bindings.exprType(for: lambda) == inferred)
            guard case let .lambdaLiteral(names, body, label, _) = fixture.ast.arena.expr(lambda) else {
                Issue.record("Missing predicate for \(method)")
                continue
            }
            #expect(names.map(interner.resolve) == (indexed ? ["index", "value"] : []))
            #expect(label.map(interner.resolve) == method)
            #expect(sema.bindings.exprType(for: body) == types.booleanType)
        }

        let filter = try fixture.memberCall("filterIsInstance")
        let materialization = try fixture.memberCall("toList")
        #expect(sema.bindings.exprType(for: filter.receiver) == mixed)
        #expect(materialization.receiver == filter.id)
        let signature = try fixture.checkCall(
            filter.id, to: "kotlin.sequences.filterIsInstance", typeArguments: [int], mapping: [:], result: sequence
        )
        #expect(signature.receiverType == star)
        #expect(signature.reifiedTypeParameterIndices == [0])
        #expect(signature.parameterTypes.isEmpty)
        let list = try fixture.nominal("kotlin.collections.List", [.invariant(int)])
        _ = try fixture.checkCall(
            materialization.id, to: "kotlin.sequences.toList", typeArguments: [int], mapping: [:], result: list
        )
    }
}
