@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapTraversalBindingTests {
    @Test
    func entryTypesFollowTheReceiverThroughProjectionAndInheritance() throws {
        let fixture = try CollectionCallFixture("""
            package golden.sema

            abstract class CustomMap : Map<String?, Int?>

            fun mapAsIterable(values: Map<String?, Int?>) = values.asIterable()

            fun mapAsSequence(values: Map<String?, Int?>) = values.asSequence()

            fun <K, V> genericMapAsIterable(values: Map<out K, V>) = values.asIterable()

            fun <K, V> genericMapAsSequence(values: Map<out K, V>) = values.asSequence()

            fun customMapAsSequence(values: CustomMap) = values.asSequence()
            """)
        let sema = fixture.sema
        let interner = fixture.ctx.interner
        let nullableKey = sema.types.makeNullable(sema.types.stringType)
        let nullableValue = sema.types.makeNullable(sema.types.intType)
        let custom = try #require(sema.symbols.lookupNominal(fqName: fixture.path("golden.sema.CustomMap")))
        let customClass = try #require(sema.symbols.symbol(custom))
        #expect(customClass.kind == .class)
        #expect(customClass.visibility == .public)
        #expect(customClass.flags.contains(.abstractType))

        for (function, method) in [
            ("mapAsIterable", "asIterable"),
            ("mapAsSequence", "asSequence"),
            ("genericMapAsIterable", "asIterable"),
            ("genericMapAsSequence", "asSequence"),
            ("customMapAsSequence", "asSequence"),
        ] {
            let wrapper = try #require(sema.symbols.lookup(fqName: fixture.path("golden.sema." + function)))
            let symbol = try #require(sema.symbols.symbol(wrapper))
            #expect(symbol.kind == .function)
            #expect(symbol.visibility == .public)
            let signature = try #require(sema.symbols.functionSignature(for: wrapper))
            #expect(signature.receiverType == nil)
            let declaration = try #require(topLevelFunction(named: function, in: fixture.ast, interner: interner))
            guard case let .expr(call, _) = declaration.body,
                  case let .memberCall(receiver, callee, _, args, _) = fixture.ast.arena.expr(call)
            else {
                Issue.record("Missing member call in \(function)")
                continue
            }
            #expect(interner.resolve(callee) == method)
            #expect(args.isEmpty)
            let projected = function.hasPrefix("generic")
            let parameters = fixture.typeParameters(of: signature)
            try #require(parameters.count == (projected ? 2 : 0))
            let names = signature.typeParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(names.map(interner.resolve) == (projected ? ["K", "V"] : []))
            let key = projected ? parameters[0] : nullableKey
            let value = projected ? parameters[1] : nullableValue
            let input = try function == "customMapAsSequence"
                ? fixture.nominal("golden.sema.CustomMap")
                : fixture.nominal("kotlin.collections.Map", [projected ? .out(key) : .invariant(key), .invariant(value)])
            #expect(signature.parameterTypes == [input])
            #expect(sema.bindings.exprType(for: receiver) == input)
            let parameter = try #require(sema.bindings.identifierSymbol(for: receiver))
            #expect(signature.valueParameterSymbols == [parameter])
            let valueParameter = try #require(sema.symbols.symbol(parameter))
            #expect(valueParameter.kind == .valueParameter)
            #expect(interner.resolve(valueParameter.name) == "values")
            let view = method == "asIterable" ? "kotlin.collections.Iterable" : "kotlin.sequences.Sequence"
            func result(_ key: TypeID, _ value: TypeID) throws -> TypeID {
                let entry = try fixture.nominal("kotlin.collections.Map.Entry", [.invariant(key), .invariant(value)])
                return try fixture.nominal(view, [.invariant(entry)])
            }
            let expected = try result(key, value)
            #expect(signature.returnType == expected)
            let selected = try fixture.checkCall(
                call, to: "kotlin.collections." + method, typeArguments: [key, value], mapping: [:], result: expected
            )
            let generic = fixture.typeParameters(of: selected)
            try #require(generic.count == 2)
            let projectedMap = try fixture.nominal("kotlin.collections.Map", [.out(generic[0]), .invariant(generic[1])])
            let declaredView = try result(generic[0], generic[1])
            #expect(selected.receiverType == projectedMap)
            #expect(selected.parameterTypes.isEmpty)
            #expect(selected.returnType == declaredView)
        }
    }
}
