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
        let callerName = interner.intern("caller")
        let caller = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 8103), name: callerName, params: [], returnType: types.unitType,
            body: [.call(symbol: callSymbol, callee: callee, arguments: arguments, result: result, canThrow: false),
                   .returnUnit],
            isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [caller])], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try ABILoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let lowered = try findKIRFunction(named: "caller", in: module, interner: interner)
        let calls = loweringCalls(in: lowered.body)
        let call = try #require(calls.first)
        #expect(call.callee == callee)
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
}
