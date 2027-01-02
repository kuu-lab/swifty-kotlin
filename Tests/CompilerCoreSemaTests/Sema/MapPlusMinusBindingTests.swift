@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapPlusMinusBindingTests {
    @Test
    func operatorsAndNamedArgumentsChooseTheSameMapOverloads() throws {
        let fixture = try CollectionCallFixture("""
            fun plusPair(source: Map<String, Int>, pair: Pair<String, Int>): Map<String, Int> = source + pair

            fun plusMap(source: Map<String, Int>, other: Map<String, Int>): Map<String, Int> = source + other

            fun plusIterable(
                source: Map<String, Int>,
                pairs: Iterable<Pair<String, Int>>
            ): Map<String, Int> = source + pairs

            fun plusSequence(
                source: Map<String, Int>,
                pairs: Sequence<Pair<String, Int>>
            ): Map<String, Int> = source.plus(pairs)

            fun plusArray(
                source: Map<String, Int>,
                pairs: Array<out Pair<String, Int>>
            ): Map<String, Int> = source + pairs

            fun minusKey(source: Map<String, Int>, key: String): Map<String, Int> = source - key

            fun minusIterable(source: Map<String, Int>, keys: Iterable<String>): Map<String, Int> = source - keys

            fun <K, V> removeFromSequence(map: Map<out K, V>, keys: Sequence<K>): Map<K, V> = map - keys

            fun <K, V> removeFromArray(map: Map<out K, V>, keys: Array<out K>): Map<K, V> = map - keys

            fun main() {
                val map: Map<String?, Int?> = linkedMapOf("a" to 1, null to null, "b" to 2)
                val sequenceResult = removeFromSequence(map, sequenceOf("b", "missing", "b"))
                val arrayResult = removeFromArray(map, arrayOf("a", "missing", "a"))
                val iterableResult = map - listOf(null)
                val keyResult = map - "b"

                println(sequenceResult)
                println(arrayResult)
                println(iterableResult)
                println(keyResult)
            }

            fun controls(
                source: Map<String, Int>, pair: Pair<String, Int>, other: Map<String, Int>,
                iterable: Iterable<Pair<String, Int>>, sequence: Sequence<Pair<String, Int>>,
                array: Array<out Pair<String, Int>>, key: String, keys: Iterable<String>
            ) {
                val namedPair = source.plus(pair = pair)
                val namedMap = source.plus(map = other)
                val namedIterable = source.plus(pairs = iterable)
                val namedSequence = source.plus(pairs = sequence)
                val namedArray = source.plus(pairs = array)
                val namedKey = source.minus(key = key)
                val namedKeys = source.minus(keys = keys)
                val sequenceOperator = source + sequence
            }
            """)
        let sema = fixture.sema
        let types = sema.types
        let interner = fixture.ctx.interner
        let key = types.stringType
        let value = types.intType
        func map(_ key: TypeID, _ value: TypeID, projected: Bool = false) throws -> TypeID {
            try fixture.nominal("kotlin.collections.Map", [projected ? .out(key) : .invariant(key), .invariant(value)])
        }
        func operand(_ name: String, key: TypeID, value: TypeID, declared: Bool) throws -> TypeID {
            let pair = try fixture.nominal("kotlin.Pair", [.invariant(key), .invariant(value)])
            switch name {
            case "plusPair": return pair
            case "plusMap": return try map(key, value, projected: declared)
            case "plusIterable": return try fixture.nominal("kotlin.collections.Iterable", [.invariant(pair)])
            case "plusSequence": return try fixture.nominal("kotlin.sequences.Sequence", [.invariant(pair)])
            case "plusArray": return try fixture.nominal("kotlin.Array", [.out(pair)])
            case "minusKey": return key
            case "minusIterable": return try fixture.nominal("kotlin.collections.Iterable", [.invariant(key)])
            case "removeFromSequence": return try fixture.nominal("kotlin.sequences.Sequence", [.invariant(key)])
            case "removeFromArray": return try fixture.nominal("kotlin.Array", [.out(key)])
            default:
                Issue.record("Unknown Map overload \(name)")
                return types.errorType
            }
        }
        var selected: [String: SymbolID] = [:]
        for (wrapper, operation, label, namedLocal) in [
            ("plusPair", "plus", "pair", "namedPair"),
            ("plusMap", "plus", "map", "namedMap"),
            ("plusIterable", "plus", "pairs", "namedIterable"),
            ("plusSequence", "plus", "pairs", "namedSequence"),
            ("plusArray", "plus", "pairs", "namedArray"),
            ("minusKey", "minus", "key", "namedKey"),
            ("minusIterable", "minus", "keys", "namedKeys"),
            ("removeFromSequence", "minus", "keys", nil),
            ("removeFromArray", "minus", "keys", nil),
        ] as [(String, String, String, String?)] {
            let declaration = try #require(topLevelFunction(named: wrapper, in: fixture.ast, interner: interner))
            guard case let .expr(call, _) = declaration.body else {
                Issue.record("Missing expression body for \(wrapper)")
                continue
            }
            let receiver: ExprID
            let argument: ExprID
            switch fixture.ast.arena.expr(call) {
            case let .binary(op, lhs, rhs, _):
                #expect(op == (operation == "plus" ? .add : .subtract))
                receiver = lhs
                argument = rhs
            case let .memberCall(base, name, _, args, _):
                #expect(wrapper == "plusSequence")
                #expect(interner.resolve(name) == operation)
                receiver = base
                argument = try #require(args.first).expr
            default:
                Issue.record("Missing Map operation for \(wrapper)")
                continue
            }
            let id = try #require(sema.symbols.lookup(fqName: fixture.path(wrapper)))
            let outer = try #require(sema.symbols.functionSignature(for: id))
            let parameters = fixture.typeParameters(of: outer)
            let projected = namedLocal == nil
            try #require(parameters.count == (projected ? 2 : 0))
            let k = projected ? parameters[0] : key
            let v = projected ? parameters[1] : value
            let input = try map(k, v, projected: projected)
            let rhs = try operand(wrapper, key: k, value: v, declared: false)
            let result = try map(k, v)
            #expect(outer.parameterTypes == [input, rhs])
            #expect(outer.returnType == result)
            let inputSymbol = try #require(sema.bindings.identifierSymbol(for: receiver))
            let operandSymbol = try #require(sema.bindings.identifierSymbol(for: argument))
            #expect(outer.valueParameterSymbols == [inputSymbol, operandSymbol])
            #expect(sema.bindings.exprType(for: receiver) == input)
            #expect(sema.bindings.exprType(for: argument) == rhs)
            let method = "kotlin.collections." + operation
            let signature = try fixture.checkCall(call, to: method, typeArguments: [k, v], mapping: [0: 0], result: result)
            let generic = fixture.typeParameters(of: signature)
            try #require(generic.count == 2)
            let declaredInput = try map(generic[0], generic[1], projected: true)
            let declaredOutput = try map(generic[0], generic[1])
            let declaredArgument = try operand(wrapper, key: generic[0], value: generic[1], declared: true)
            #expect(signature.receiverType == declaredInput)
            #expect(signature.parameterTypes == [declaredArgument])
            #expect(signature.returnType == declaredOutput)
            let names = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(names.map(interner.resolve) == [label])
            let binding = try #require(sema.bindings.callBinding(for: call))
            selected[wrapper] = binding.chosenCallee
            if let namedLocal {
                for local in wrapper == "plusSequence" ? [namedLocal, "sequenceOperator"] : [namedLocal] {
                    let other = try fixture.initializer(local)
                    _ = try fixture.checkCall(other, to: method, typeArguments: [k, v], mapping: [0: 0], result: result)
                    #expect(sema.bindings.callBinding(for: other)?.chosenCallee == binding.chosenCallee)
                }
            }
        }
        #expect(Set(selected.values).count == 9)
        let nullable = [types.makeNullable(key), types.makeNullable(value)]
        let result = try map(nullable[0], nullable[1])
        let literal = try fixture.initializer("map")
        _ = try fixture.checkCall(
            literal, to: "kotlin.collections.linkedMapOf", typeArguments: nullable, mapping: [0: 0, 1: 0, 2: 0], result: result
        )
        for (local, wrapper, factory, container) in [
            ("sequenceResult", "removeFromSequence", "kotlin.sequences.sequenceOf", "kotlin.sequences.Sequence"),
            ("arrayResult", "removeFromArray", "kotlin.arrayOf", "kotlin.Array"),
        ] {
            let call = try fixture.initializer(local)
            _ = try fixture.checkCall(call, to: wrapper, typeArguments: nullable, mapping: [0: 0, 1: 1], result: result)
            guard case let .call(_, _, arguments, _) = fixture.ast.arena.expr(call) else {
                Issue.record("Missing removal call for \(local)")
                continue
            }
            try #require(arguments.count == 2)
            let keys = try fixture.nominal(container, [.invariant(key)])
            _ = try fixture.checkCall(
                arguments[1].expr, to: factory, typeArguments: [key], mapping: [0: 0, 1: 0, 2: 0], result: keys
            )
        }
        for (local, wrapper) in [("iterableResult", "minusIterable"), ("keyResult", "minusKey")] {
            let call = try fixture.initializer(local)
            _ = try fixture.checkCall(call, to: "kotlin.collections.minus", typeArguments: nullable, mapping: [0: 0], result: result)
            let chosen = try #require(sema.bindings.callBinding(for: call))
            #expect(chosen.chosenCallee == selected[wrapper])
        }
    }
}
