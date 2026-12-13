import Foundation

enum LeanSequencePipelineRewritePlanner {
    enum Operation: UInt8, Equatable {
        case take = 1
        case drop = 2
        case takeWhile = 3
        case dropWhile = 4
    }

    enum LambdaContext: UInt8, Equatable {
        case unused = 0
        case empty = 1
        case captured = 2
    }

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

    static func plan(_ input: Input) -> Plan {
        let row = SequencePipelineRewritePlanInput(
            symbolOperationCode: input.symbolOperation?.rawValue ?? 0,
            calleeOperationCode: input.calleeOperation?.rawValue ?? 0,
            hasSymbol: input.hasSymbol ? 1 : 0,
            sourceBacked: input.sourceBacked ? 1 : 0,
            runtimeBox: input.runtimeBox ? 1 : 0,
            receiverIsArray: input.receiverIsArray ? 1 : 0,
            argumentCount: input.argumentCount,
            lambdaHasCapture: input.lambdaHasCapture ? 1 : 0,
            hasThrownResult: input.hasThrownResult ? 1 : 0
        )
        let result = requireLeanResult(LeanParser.sequencePipelineRewritePlan(row))
        guard result.useRuntimeBridge <= 1,
              let lambdaContext = LambdaContext(rawValue: result.lambdaContext) else {
            preconditionFailure("Lean sequence pipeline plan returned invalid result tags")
        }
        let operation = Operation(rawValue: result.operationCode)
        guard operation != nil || result.operationCode == 0,
              result.forwardThrownResult <= 1 else {
            preconditionFailure("Lean sequence pipeline plan returned invalid result tags")
        }
        return Plan(
            operation: operation,
            usesRuntimeBridge: result.useRuntimeBridge == 1,
            lambdaContext: lambdaContext,
            forwardsThrownResult: result.forwardThrownResult == 1
        )
    }
}
