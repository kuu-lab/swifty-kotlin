@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapFilterDestinationBindingTests {
    @Test
    func positionalFiltersPreserveTheWideDestinationAndTypedEntry() throws {
        let fixture = try CollectionCallFixture("""
            fun mapFilterToCase(source: Map<String, Int>, destination: MutableMap<Any?, Any?>): MutableMap<Any?, Any?> {
                return source.filterTo(destination) { entry -> entry.value > 1 }
            }

            fun mapFilterNotToCase(source: Map<String, Int>, destination: MutableMap<Any?, Any?>): MutableMap<Any?, Any?> {
                return source.filterNotTo(destination) { entry -> entry.value > 1 }
            }
            """)
        let sema = fixture.sema
        let types = sema.types
        let interner = fixture.ctx.interner
        let inputArguments: [TypeArg] = [.invariant(types.stringType), .invariant(types.intType)]
        let input = try fixture.nominal("kotlin.collections.Map", inputArguments)
        let entry = try fixture.nominal("kotlin.collections.Map.Entry", inputArguments)
        let predicate = fixture.function([entry], returning: types.booleanType)
        let destination = try fixture.nominal("kotlin.collections.MutableMap", [
            .invariant(types.nullableAnyType), .invariant(types.nullableAnyType),
        ])
        for (wrapper, name) in [("mapFilterToCase", "filterTo"), ("mapFilterNotToCase", "filterNotTo")] {
            let owner = try #require(sema.symbols.lookup(fqName: fixture.path(wrapper)))
            let outer = try #require(sema.symbols.functionSignature(for: owner))
            #expect(outer.parameterTypes == [input, destination])
            #expect(outer.returnType == destination)
            let call = try fixture.memberCall(name)
            try #require(call.arguments.count == 2)
            let sourceSymbol = try #require(sema.bindings.identifierSymbol(for: call.receiver))
            let destinationSymbol = try #require(sema.bindings.identifierSymbol(for: call.arguments[0]))
            #expect(outer.valueParameterSymbols == [sourceSymbol, destinationSymbol])
            #expect(sema.bindings.exprType(for: call.receiver) == input)
            #expect(sema.bindings.exprType(for: call.arguments[0]) == destination)
            let signature = try fixture.checkCall(
                call.id, to: "kotlin.collections." + name, typeArguments: [types.stringType, types.intType, destination],
                mapping: [0: 0, 1: 1], result: destination
            )
            let parameters = fixture.typeParameters(of: signature)
            try #require(parameters.count == 3)
            let (k, v, m) = (parameters[0], parameters[1], parameters[2])
            let map = try fixture.nominal("kotlin.collections.Map", [.out(k), .invariant(v)])
            let bound = try fixture.nominal("kotlin.collections.MutableMap", [.in(k), .in(v)])
            let genericEntry = try fixture.nominal("kotlin.collections.Map.Entry", [.invariant(k), .invariant(v)])
            let genericPredicate = fixture.function([genericEntry], returning: types.booleanType)
            #expect(signature.receiverType == map)
            #expect(signature.parameterTypes == [m, genericPredicate])
            #expect(signature.returnType == m)
            #expect(signature.typeParameterUpperBounds.last == bound)
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(labels.map(interner.resolve) == ["destination", "predicate"])

            let lambda = call.arguments[1]
            #expect(sema.bindings.exprType(for: lambda) == predicate)
            guard case let .lambdaLiteral(names, body, label, _) = fixture.ast.arena.expr(lambda),
                  case let .binary(.greaterThan, value, threshold, _) = fixture.ast.arena.expr(body),
                  case let .memberCall(parameter, _, _, _, _) = fixture.ast.arena.expr(value)
            else {
                Issue.record("Missing entry.value comparison for \(name)")
                continue
            }
            #expect(names.map(interner.resolve) == ["entry"])
            #expect(label.map(interner.resolve) == name)
            #expect(sema.bindings.exprType(for: parameter) == entry)
            #expect(sema.bindings.exprType(for: value) == types.intType)
            #expect(sema.bindings.exprType(for: threshold) == types.intType)
            #expect(sema.bindings.exprType(for: body) == types.booleanType)
            let property = try #require(sema.bindings.identifierSymbol(for: value))
            let symbol = try #require(sema.symbols.symbol(property))
            #expect(symbol.kind == .property)
            #expect(symbol.fqName == fixture.path("kotlin.collections.Map.Entry.value"))
        }
    }
}
