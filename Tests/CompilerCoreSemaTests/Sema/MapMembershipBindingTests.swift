@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapMembershipBindingTests {
    @Test
    func keyOperatorsAndValueQueriesBindDifferentSignatures() throws {
        let fixture = try CollectionCallFixture("""
            private data class EqualKey(val value: Int)

            private class CustomMap(private val backing: Map<String, Int?>) : Map<String, Int?> by backing

            private fun customMapContains(custom: CustomMap): Boolean = custom.contains("custom")

            fun main() {
                val map: Map<String, Int?> = mapOf("present" to null, "number" to 1)
                val present: Boolean = "present" in map
                val missing: Boolean = "missing" in map
                val explicitPresent: Boolean = map.contains("present")
                val nullValue: Boolean = map.containsValue(null)
                val integerValue: Boolean = map.containsValue(1)

                val nullableMap: Map<String?, Int?> = mapOf(null to null, "value" to 2)
                val nullableKey: String? = null
                val nullableMembership: Boolean = nullableKey in nullableMap
                val explicitNullKey: Boolean = nullableMap.contains(null)

                val equalKeys: Map<EqualKey, String?> = mapOf(EqualKey(7) to null)
                val equalKeyMembership: Boolean = EqualKey(7) in equalKeys
                val missingEqualKey: Boolean = equalKeys.contains(EqualKey(8))

                val boxedKeys: Map<Int, String?> = mapOf(1 to null)
                val boxedMembership: Boolean = 1 in boxedKeys
                val missingBoxedKey: Boolean = boxedKeys.contains(2)
                val delegatedMembership: Boolean = customMapContains(CustomMap(mapOf("custom" to 1)))
            }
            """)
        let sema = fixture.sema
        let types = sema.types
        let string = types.stringType
        let int = types.intType
        let nullableString = types.makeNullable(string)
        let nullableInt = types.makeNullable(int)
        let equalKey = try fixture.nominal("EqualKey")
        let custom = try fixture.nominal("CustomMap")
        let wrapper = try #require(topLevelFunction(named: "customMapContains", in: fixture.ast, interner: fixture.ctx.interner))
        guard case let .expr(customCall, _) = wrapper.body else {
            Issue.record("Missing delegated membership check")
            return
        }
        var keyDeclarations: Set<SymbolID> = []
        for (local, isOperator, key, value, argumentType) in [
            ("present", true, string, nullableInt, string),
            ("missing", true, string, nullableInt, string),
            ("explicitPresent", false, string, nullableInt, string),
            ("nullableMembership", true, nullableString, nullableInt, nullableString),
            ("explicitNullKey", false, nullableString, nullableInt, types.nullableNothingType),
            ("equalKeyMembership", true, equalKey, nullableString, equalKey),
            ("missingEqualKey", false, equalKey, nullableString, equalKey),
            ("boxedMembership", true, int, nullableString, int),
            ("missingBoxedKey", false, int, nullableString, int),
            ("customMapContains", false, string, nullableInt, string),
        ] {
            let call = try local == "customMapContains" ? customCall : fixture.initializer(local)
            let receiver: ExprID
            let argument: ExprID
            switch fixture.ast.arena.expr(call) {
            case let .inExpr(lhs, rhs, _):
                #expect(isOperator)
                receiver = rhs
                argument = lhs
            case let .memberCall(base, method, _, args, _):
                #expect(!isOperator)
                #expect(fixture.ctx.interner.resolve(method) == "contains")
                receiver = base
                argument = try #require(args.first).expr
            default:
                Issue.record("Missing contains expression for \(local)")
                continue
            }
            let map = try fixture.nominal("kotlin.collections.Map", [.invariant(key), .invariant(value)])
            let expectedReceiver = call == customCall ? custom : map
            #expect(sema.bindings.exprType(for: receiver) == expectedReceiver)
            #expect(sema.bindings.exprType(for: argument) == argumentType)
            let signature = try fixture.checkCall(
                call, to: "kotlin.collections.contains", typeArguments: [key, value], mapping: [0: 0], result: types.booleanType
            )
            let binding = try #require(sema.bindings.callBinding(for: call))
            keyDeclarations.insert(binding.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.flags.contains(.operatorFunction))
            let parameters = fixture.typeParameters(of: signature)
            try #require(parameters.count == 2)
            let projected = try fixture.nominal("kotlin.collections.Map", [.out(parameters[0]), .invariant(parameters[1])])
            #expect(signature.receiverType == projected)
            #expect(signature.parameterTypes == [parameters[0]])
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(labels.map(fixture.ctx.interner.resolve) == ["key"])
            #expect(signature.returnType == types.booleanType)
        }
        #expect(keyDeclarations.count == 1)
        let map = try fixture.nominal("kotlin.collections.Map", [.invariant(string), .invariant(nullableInt)])
        for (local, argumentType) in [("nullValue", types.nullableNothingType), ("integerValue", int)] {
            let call = try fixture.initializer(local)
            guard case let .memberCall(receiver, _, _, args, _) = fixture.ast.arena.expr(call) else {
                Issue.record("Missing value query for \(local)")
                continue
            }
            let argument = try #require(args.first).expr
            #expect(sema.bindings.exprType(for: receiver) == map)
            #expect(sema.bindings.exprType(for: argument) == argumentType)
            let signature = try fixture.checkCall(
                call, to: "kotlin.collections.Map.containsValue", typeArguments: [string, nullableInt],
                mapping: [0: 0], result: types.booleanType
            )
            let parameters = fixture.typeParameters(of: signature)
            try #require(parameters.count == 2)
            let owner = try fixture.nominal("kotlin.collections.Map", parameters.map(TypeArg.invariant))
            #expect(signature.classTypeParameterCount == 2)
            #expect(signature.receiverType == owner)
            #expect(signature.parameterTypes == [parameters[1]])
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(labels.map(fixture.ctx.interner.resolve) == ["value"])
            #expect(signature.returnType == types.booleanType)
        }
        let delegated = try fixture.initializer("delegatedMembership")
        let helper = try fixture.checkCall(
            delegated, to: "customMapContains", typeArguments: [], mapping: [0: 0], result: types.booleanType
        )
        #expect(helper.parameterTypes == [custom])
        #expect(helper.returnType == types.booleanType)
    }
}
