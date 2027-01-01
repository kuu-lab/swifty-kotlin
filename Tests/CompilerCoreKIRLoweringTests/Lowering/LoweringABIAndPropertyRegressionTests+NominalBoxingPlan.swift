#if canImport(Testing)
@testable import CompilerCore
import Testing

extension LoweringABIAndPropertyRegressionTests {
    @Test(arguments: [PrimitiveType.long, .ulong], [false, true])
    func nominalLongBoxUsesSelectedCarrierFlags(primitive: PrimitiveType, isStatic: Bool) throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let name = interner.intern("Word")
        let owner = symbols.define(
            kind: .class, name: name, fqName: [name], declSite: nil, visibility: .public, flags: [.valueType]
        )
        symbols.setValueClassUnderlyingType(types.make(.primitive(primitive, .nonNull)), for: owner)
        let type = types.make(.classType(ClassType(classSymbol: owner)))
        let plan = try #require(ABILoweringPass().boxingPlan(
            argType: type, paramType: types.anyType, callee: nil, types: types, interner: interner,
            boxingCalleeTable: BoxingCalleeTable(interner: interner), symbols: symbols,
            preferStaticPrimitive: isStatic
        ))
        let expected = try loweringBoxingABI(.box, for: primitive, nonNull: true, staticPrimitive: isStatic)
        #expect(plan.callee == interner.intern(expected.name))
        #expect(plan.valueClassStorage == .nonNullLong(isUnsigned: primitive == .ulong, isStatic: isStatic))

        let arena = KIRArena()
        let value = arena.appendExpr(.intLiteral(Int64.min), type: type)
        let result = arena.appendTemporary(type: types.anyType)
        var body: [KIRInstruction] = []
        emitBoxCallWithValueClassTag(
            boxPlan: BoxingPlan(interner.intern("renamedCarrier"), valueClassStorage: plan.valueClassStorage),
            value: value, rawSourceKind: types.kind(of: type), result: result, resultType: types.anyType,
            types: types, symbols: symbols, interner: interner, arena: arena, into: &body
        )
        let call = try requireLoweringRuntimeCall(
            loweringRuntimeABI("value_class_box_primitive"), in: body, interner: interner
        )
        #expect(loweringCalls(in: body).count == 1)
        #expect(call.arguments.first == value)
        #expect(call.result == result)
        let classID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: owner, symbols: symbols, interner: interner
        )
        let metadata = call.arguments.dropFirst().compactMap { operand -> Int64? in
            guard case let .intLiteral(literal) = arena.expr(operand) else { return nil }
            return literal
        }
        #expect(metadata == [classID, primitive == .ulong ? 1 : 0, isStatic ? 1 : 0])
    }

    @Test
    func nominalBoxingPlanSeparatesWrappersFromTaggedPayloads() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let table = BoxingCalleeTable(interner: interner)
        let cases: [(TypeID, BoxingPlan.ValueClassStorage)] = [
            (types.makeNullable(types.longType), .nominal),
            (types.anyType, .nominal),
            (types.stringType, .tagged),
            (types.doubleType, .tagged),
        ]
        for (index, item) in cases.enumerated() {
            let (underlying, storage) = item
            let name = interner.intern("Wrapper\(index)")
            let owner = symbols.define(
                kind: .class, name: name, fqName: [name], declSite: nil, visibility: .public, flags: [.valueType]
            )
            symbols.setValueClassUnderlyingType(underlying, for: owner)
            let type = types.make(.classType(ClassType(classSymbol: owner)))
            let plan = try #require(ABILoweringPass().boxingPlan(
                argType: type, paramType: types.anyType, callee: nil, types: types, interner: interner,
                boxingCalleeTable: table, symbols: symbols
            ))
            #expect(plan.valueClassStorage == storage)
            let arena = KIRArena()
            let value = arena.appendTemporary(type: type)
            let result = arena.appendTemporary(type: types.anyType)
            var body: [KIRInstruction] = []
            emitBoxCallWithValueClassTag(
                boxPlan: plan, value: value, rawSourceKind: types.kind(of: type), result: result,
                resultType: types.anyType, types: types, symbols: symbols, interner: interner,
                arena: arena, into: &body
            )
            let calls = loweringCalls(in: body)
            let names = calls.map { interner.resolve($0.callee) }
            let expected: [String]
            if storage == .nominal {
                expected = [try loweringRuntimeABI("value_class_box").name]
            } else {
                let carrier = underlying == types.stringType
                    ? try loweringRuntimeABI("string_from_flat")
                    : try loweringBoxingABI(.box, for: .double, nonNull: true)
                expected = [carrier.name, try loweringRuntimeABI("tag_value_class_box").name]
            }
            #expect(names == expected)
            #expect(calls.first?.arguments.first == value)
            #expect(calls.last?.result == result)
            if storage == .tagged {
                #expect(calls.first?.result == calls.last?.arguments.first)
            }
        }
    }
}
#endif
