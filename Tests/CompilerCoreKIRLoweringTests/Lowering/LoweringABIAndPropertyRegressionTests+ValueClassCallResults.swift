@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension LoweringABIAndPropertyRegressionTests {
    enum ValueClassCallResultCase: CaseIterable {
        case symbolSignature
        case nameSignature
        case erasedReferenceBacked
        case rawRuntimeFallback
        case boxedRuntimeResult
        case directRawResult
    }

    @Test(arguments: ValueClassCallResultCase.allCases)
    func valueClassCallResultConversion(testCase: ValueClassCallResultCase) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let arena = KIRArena()
        let nullableName = interner.intern("NullablePayload")
        let nullableClass = symbols.define(kind: .class, name: nullableName, fqName: [nullableName],
                                           declSite: nil, visibility: .public, flags: [.valueType])
        let nullableValue = types.make(.classType(ClassType(classSymbol: nullableClass)))
        symbols.setValueClassUnderlyingType(types.makeNullable(types.intType), for: nullableClass)
        let payloadName = interner.intern("Payload")
        let payload = symbols.define(kind: .class, name: payloadName, fqName: [payloadName],
                                     declSite: nil, visibility: .public, flags: [])
        let referenceName = interner.intern("ReferencePayload")
        let referenceClass = symbols.define(kind: .class, name: referenceName, fqName: [referenceName],
                                            declSite: nil, visibility: .public, flags: [.valueType])
        let referenceValue = types.make(.classType(ClassType(classSymbol: referenceClass)))
        symbols.setValueClassUnderlyingType(types.make(.classType(ClassType(classSymbol: payload))), for: referenceClass)

        let callee: InternedString = switch testCase {
        case .rawRuntimeFallback: interner.intern("kk_op_cast")
        case .boxedRuntimeResult: interner.intern("__kk_op_rangeUntil")
        default: interner.intern("produce")
        }
        let namedSymbol = SymbolID(rawValue: 8100)
        let resolvedSymbol = SymbolID(rawValue: 8101)
        let genericType = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 8102))))
        let namedReturn = types.makeNullable(nullableValue)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: namedReturn), for: namedSymbol)
        let resolvedReturn = testCase == .erasedReferenceBacked ? genericType : nullableValue
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: resolvedReturn), for: resolvedSymbol)
        let callSymbol: SymbolID? = switch testCase {
        case .nameSignature, .rawRuntimeFallback: nil
        default: resolvedSymbol
        }
        let resultType: TypeID = switch testCase {
        case .symbolSignature, .boxedRuntimeResult: types.anyType
        case .erasedReferenceBacked: referenceValue
        default: nullableValue
        }
        if testCase != .rawRuntimeFallback {
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: namedSymbol, name: callee, params: [], returnType: namedReturn,
                body: [.returnUnit], isSuspend: false, isInline: false
            )))
        }

        let arguments: [KIRExprID] = testCase == .rawRuntimeFallback ? [
            arena.appendTemporary(type: types.anyType),
            arena.appendExpr(.intLiteral(0), type: types.intType),
        ] : []
        let result = arena.appendTemporary(type: resultType)
        let thrown = arena.appendTemporary(type: types.nullableAnyType)
        let callerName = interner.intern("caller")
        let caller = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 8103), name: callerName, params: [], returnType: types.unitType,
            body: [.call(symbol: callSymbol, callee: callee, arguments: arguments,
                         result: result, canThrow: true, thrownResult: thrown),
                   .jumpIfNotNull(value: thrown, target: 1), .label(1), .returnUnit],
            isSuspend: false, isInline: false
        )))
        var declarations = [caller]
        var virtualResult: (value: KIRExprID, thrown: KIRExprID)?
        if testCase == .symbolSignature {
            let receiver = arena.appendTemporary(type: types.anyType)
            let value = arena.appendTemporary(type: resultType)
            let virtualThrown = arena.appendTemporary(type: types.nullableAnyType)
            virtualResult = (value, virtualThrown)
            declarations.append(arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 8104), name: interner.intern("virtualCaller"),
                params: [], returnType: types.unitType,
                body: [.virtualCall(symbol: callSymbol, callee: callee, receiver: receiver,
                                    arguments: [], result: value, canThrow: true, thrownResult: virtualThrown,
                                    dispatch: .vtable(slot: 0)),
                       .jumpIfNotNull(value: virtualThrown, target: 2), .label(2), .returnUnit],
                isSuspend: false, isInline: false
            ))))
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let lowered = try findKIRFunction(named: "caller", in: module, interner: interner)
        let calls = loweringCalls(in: lowered.body)
        let call = try #require(calls.first)
        #expect(call.callee == callee)
        let callIndex = try #require(lowered.body.firstIndex(where: { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return name == callee
        }))
        #expect(lowered.body.dropFirst(callIndex + 1).first == .jumpIfNotNull(value: thrown, target: 1))
        #expect(lowered.body.filter { $0 == .jumpIfNotNull(value: thrown, target: 1) }.count == 1)
        if let virtualResult {
            let virtual = try findKIRFunction(named: "virtualCaller", in: module, interner: interner)
            guard case let .virtualCall(_, actualCallee, _, args, raw?, _, actualThrown, dispatch)? = virtual.body.first,
                  case .vtable(slot: 0) = dispatch
            else {
                Issue.record("Expected virtual getter result conversion")
                return
            }
            #expect(actualCallee == callee)
            #expect(args.isEmpty)
            #expect(raw != virtualResult.value)
            #expect(arena.exprType(raw) == nullableValue)
            #expect(actualThrown == virtualResult.thrown)
            #expect(virtual.body.dropFirst().first == .jumpIfNotNull(value: virtualResult.thrown, target: 2))
            #expect(virtual.body.filter { $0 == .jumpIfNotNull(value: virtualResult.thrown, target: 2) }.count == 1)
            let boxed = try requireLoweringRuntimeCall(try loweringRuntimeABI("value_class_box"), in: virtual.body, interner: interner)
            #expect(boxed.arguments.first == raw)
            #expect(boxed.result == virtualResult.value)
        }
        let rawResult = try #require(call.result)
        let expected: (operation: String, returnType: TypeID, classSymbol: SymbolID, rawPayload: Bool)?
        switch testCase {
        case .symbolSignature: expected = ("value_class_box", nullableValue, nullableClass, false)
        case .nameSignature: expected = ("value_class_unbox", namedReturn, nullableClass, true)
        case .erasedReferenceBacked: expected = ("value_class_unbox", genericType, referenceClass, false)
        case .rawRuntimeFallback: expected = ("value_class_unbox", types.anyType, nullableClass, true)
        case .boxedRuntimeResult, .directRawResult: expected = nil
        }
        guard let expected else {
            #expect(calls.count == 1)
            #expect(rawResult == result)
            return
        }
        #expect(calls.count == 2)
        #expect(rawResult != result)
        #expect(arena.exprType(rawResult) == expected.returnType)
        let abi = try loweringRuntimeABI(expected.operation)
        let converted = try requireLoweringRuntimeCall(abi, in: lowered.body, interner: interner)
        #expect(converted.result == result)
        #expect(converted.arguments.first == rawResult)
        let classIDArgument = try #require(converted.arguments.last)
        let classID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: expected.classSymbol, symbols: symbols, interner: interner
        )
        #expect(arena.expr(classIDArgument) == .intLiteral(classID))
        #expect(module.isRawValueClassPayload(result) == expected.rawPayload)
    }
    @Test(arguments: [0, 1, 2, 3], [0, 1, 2])
    func erasedSmartcastRetainsValueClassRepresentation(payload: Int, storedShape: Int) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let types = fixture.types
        let symbols = fixture.symbols
        let reference = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["SmartcastPayload"])
        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["SmartcastValue"], flags: [.valueType])
        let target = types.make(.classType(ClassType(classSymbol: owner)))
        let underlying: TypeID = switch payload {
        case 0: types.makeNullable(types.intType)
        case 1: types.make(.classType(ClassType(classSymbol: reference)))
        case 2: types.intType
        default: types.unitType
        }
        symbols.setValueClassUnderlyingType(underlying, for: owner)
        let storedType: TypeID = switch storedShape {
        case 0: types.intType
        case 1: types.anyType
        default: types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: -123))))
        }
        let erased = storedShape != 0
        let value = fixture.kirArena.appendTemporary(type: storedType)
        let before = fixture.kirArena.expressions.count
        var body: [KIRInstruction] = []
        let converted = fixture.driver.callLowerer.materializeSmartcastedValueClassValue(
            value, boundType: target, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &body
        )
        if !erased || payload == 3 {
            #expect(converted == nil)
            #expect(body.isEmpty)
            #expect(fixture.kirArena.expressions.count == before + (erased ? 1 : 0))
            return
        }
        let result = try #require(converted)
        #expect(fixture.kirArena.exprType(result) == target)
        let abi = if payload == 2 {
            try loweringBoxingABI(.unbox, for: .int, nonNull: true, staticPrimitive: true)
        } else {
            try loweringRuntimeABI("value_class_unbox")
        }
        let call = try requireLoweringRuntimeCall(abi, in: body, interner: fixture.interner)
        #expect(call.result == result)
        #expect(call.arguments.first == value)
        #expect(call.arguments.count == (payload == 2 ? 1 : 2))
        #expect(!call.canThrow)
        if payload != 2 {
            let classID = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: owner, sema: fixture.sema, interner: fixture.interner
            )
            let token = try #require(call.arguments.last)
            #expect(fixture.kirArena.expr(token) == .intLiteral(classID))
            #expect(fixture.kirArena.exprType(token) == types.intType)
        }
    }

}
