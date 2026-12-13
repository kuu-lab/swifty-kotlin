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
}
