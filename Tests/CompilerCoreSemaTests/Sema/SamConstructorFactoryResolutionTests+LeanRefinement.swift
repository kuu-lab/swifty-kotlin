#if canImport(Testing)
@testable import CompilerCore
import Testing

extension SamConstructorFactoryResolutionTests {
    @Test(arguments: [
        (0, 0, true), (0, 1, true), (0, 2, false),
        (1, 0, false), (1, 1, true), (2, 1, false), (2, 2, true),
    ])
    func leanFactoryLambdaArity(lambdaParams: Int, functionParams: Int, accepted: Bool) {
        #expect(LeanParser.samFactoryAcceptsLambdaArity(
            lambdaParams: lambdaParams, functionParams: functionParams
        ) == accepted)
    }

    @Test
    func leanReturnTypeRefinementComparesOnlyCallableInputs() {
        let first = TypeID(rawValue: 0)
        let second = TypeID(rawValue: Int32.min)
        let result = TypeID(rawValue: 2)
        let shape = FunctionType(contextReceivers: [second], params: [first], returnType: result)
        let differentResult = FunctionType(
            contextReceivers: [second],
            params: [first],
            returnType: first,
            isCallableReference: true,
            nullability: .nullable,
            throws: [second]
        )
        let mismatches = [
            FunctionType(contextReceivers: [second], params: [second], returnType: result),
            FunctionType(contextReceivers: [first], params: [first], returnType: result),
            FunctionType(params: [first, second], returnType: result),
            FunctionType(contextReceivers: [second], receiver: first, params: [first], returnType: result),
            FunctionType(contextReceivers: [second], params: [first], returnType: result, isSuspend: true),
        ]

        #expect(LeanParser.samFactoryAllowsReturnTypeRefinement([(shape, false), (differentResult, true)]))
        #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([(shape, false), (differentResult, false)]))
        #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([(shape, true), (nil, false)]))
        #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([]))
        for mismatch in mismatches {
            #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([
                (shape, true), (differentResult, false), (mismatch, true),
            ]))
        }
    }
}
#endif
