import Testing
@testable import CompilerCore

extension ContextFunctionTypeTests {
    @Test func contextualConversionPartitionsParametersAndPreservesSourceTraits() throws {
        let types = TypeSystem()
        let source = types.make(.functionType(FunctionType(
            params: [types.stringType, types.charType, types.intType, types.longType, types.doubleType],
            returnType: types.stringType,
            isSuspend: true,
            isCallableReference: true,
            nullability: .nullable,
            throws: [types.anyType]
        )))
        let target = types.make(.functionType(FunctionType(
            contextReceivers: [types.anyType, types.anyType],
            receiver: types.anyType,
            params: [types.anyType, types.anyType],
            returnType: types.unitType
        )))
        let expected = FunctionType(
            contextReceivers: [types.stringType, types.charType],
            receiver: types.intType,
            params: [types.longType, types.doubleType],
            returnType: types.stringType,
            isSuspend: true,
            isCallableReference: true,
            nullability: .nullable,
            throws: [types.anyType]
        )

        let converted = try #require(types.contextualFunctionConversionType(from: source, to: target))
        #expect(types.kind(of: converted) == .functionType(expected))
    }

    @Test func contextualConversionComposesWithSuspendConversion() throws {
        let types = TypeSystem()
        let source = types.make(.functionType(FunctionType(
            params: [types.stringType, types.intType],
            returnType: types.unitType,
            throws: [types.anyType]
        )))
        let target = types.make(.functionType(FunctionType(
            contextReceivers: [types.stringType],
            receiver: types.intType,
            params: [],
            returnType: types.unitType,
            isSuspend: true
        )))
        let expected = FunctionType(
            contextReceivers: [types.stringType],
            receiver: types.intType,
            params: [],
            returnType: types.unitType,
            isSuspend: true,
            throws: [types.anyType]
        )

        let converted = try #require(types.functionArgumentConversionType(from: source, to: target))
        #expect(types.kind(of: converted) == .functionType(expected))
    }

    @Test func contextualConversionBindingMatchesLegacyEligibilityAndOffsets() throws {
        var inputs: [ContextualFunctionConversionInput] = []
        var expected: [ContextualFunctionConversionResult] = []
        for sourceContexts: UInt64 in 0...1 {
            for sourceHasReceiver in [false, true] {
                for targetContexts: UInt64 in [0, 1, 2, 256] {
                    for targetHasReceiver in [false, true] {
                        for targetParams: UInt64 in 0...2 {
                            let paramsStart = targetContexts + (targetHasReceiver ? 1 : 0)
                            let arity = paramsStart + targetParams
                            for sourceParams in (arity > 0 ? arity - 1 : arity)...(arity + 1) {
                                inputs.append(ContextualFunctionConversionInput(
                                    sourceContexts: sourceContexts, sourceHasReceiver: sourceHasReceiver,
                                    sourceParams: sourceParams, targetContexts: targetContexts,
                                    targetHasReceiver: targetHasReceiver, targetParams: targetParams
                                ))
                                let accepted = sourceContexts == 0 && !sourceHasReceiver
                                    && targetContexts > 0 && sourceParams == arity
                                expected.append(ContextualFunctionConversionResult(
                                    accepted: accepted, contextEnd: accepted ? targetContexts : 0,
                                    paramsStart: accepted ? paramsStart : 0
                                ))
                            }
                        }
                    }
                }
            }
        }
        #expect(try #require(LeanParser.runWordBatch(inputs)) == expected)
    }
}
