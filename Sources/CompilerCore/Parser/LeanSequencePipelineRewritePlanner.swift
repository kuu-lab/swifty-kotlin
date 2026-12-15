import Foundation

enum LeanSequencePipelineRewritePlanner {
    typealias Operation = LeanBindings.SequencePipelineRewrite.Operation
    typealias LambdaContext = LeanBindings.SequencePipelineRewrite.LambdaContext

    struct Input: Equatable {
        let symbolOperation: Operation?
        let calleeOperation: Operation?
        let hasSymbol: Bool
        let sourceBacked: Bool
        let runtimeBox: Bool
        let receiverIsArray: Bool
        let argumentCount: UInt8
        let lambdaHasCapture: Bool
        let hasThrownResult: Bool
    }

    struct Plan: Equatable {
        let operation: Operation?
        let usesRuntimeBridge: Bool
        let lambdaContext: LambdaContext
        let forwardsThrownResult: Bool
    }

    private static func operationCode(_ operation: Operation?) -> UInt8 {
        switch operation {
        case nil: 0
        case .take: 1
        case .drop: 2
        case .takeWhile: 3
        case .dropWhile: 4
        }
    }

    static func plan(_ input: Input) -> Plan {
        let row = SequencePipelineRewritePlanInput(
            symbolOperationCode: operationCode(input.symbolOperation),
            calleeOperationCode: operationCode(input.calleeOperation),
            hasSymbol: input.hasSymbol,
            sourceBacked: input.sourceBacked,
            runtimeBox: input.runtimeBox,
            receiverIsArray: input.receiverIsArray,
            argumentCount: input.argumentCount,
            lambdaHasCapture: input.lambdaHasCapture,
            hasThrownResult: input.hasThrownResult
        )
        let result = requireLeanResult(LeanParser.sequencePipelineRewritePlan(row))
        return Plan(
            operation: result.operation,
            usesRuntimeBridge: result.useRuntimeBridge,
            lambdaContext: result.lambdaContext,
            forwardsThrownResult: result.forwardThrownResult
        )
    }
}
