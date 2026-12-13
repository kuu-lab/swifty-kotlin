import Testing
@testable import CompilerCore

@Suite("Sequence pipeline rewrite planner")
struct SequencePipelineRewritePlannerTests {
    typealias Operation = LeanSequencePipelineRewritePlanner.Operation
    typealias LambdaContext = LeanSequencePipelineRewritePlanner.LambdaContext
    typealias Input = LeanSequencePipelineRewritePlanner.Input
    typealias Plan = LeanSequencePipelineRewritePlanner.Plan

    private func reference(_ input: Input) -> Plan {
        let operation = input.hasSymbol ? input.symbolOperation : input.calleeOperation
        guard let operation else {
            return Plan(operation: nil, usesRuntimeBridge: false, lambdaContext: .unused, forwardsThrownResult: false)
        }
        let hasReceiverAndArguments: Bool
        switch operation {
        case .take, .drop:
            hasReceiverAndArguments = input.argumentCount == 2
        case .takeWhile, .dropWhile:
            hasReceiverAndArguments = input.argumentCount == 2 || input.argumentCount == 3
        }
        let usesRuntimeBridge = input.runtimeBox
            && (!input.sourceBacked || input.runtimeBox)
            && !input.receiverIsArray
            && hasReceiverAndArguments
        let lambdaContext: LambdaContext
        switch (operation, usesRuntimeBridge, input.lambdaHasCapture) {
        case (.takeWhile, true, true), (.dropWhile, true, true):
            lambdaContext = .captured
        case (.takeWhile, true, false), (.dropWhile, true, false):
            lambdaContext = .empty
        default:
            lambdaContext = .unused
        }
        let forwardsThrownResult = usesRuntimeBridge
            && input.hasThrownResult
            && (operation == .take || operation == .drop)
        return Plan(
            operation: operation,
            usesRuntimeBridge: usesRuntimeBridge,
            lambdaContext: lambdaContext,
            forwardsThrownResult: forwardsThrownResult
        )
    }

    @Test("Lean decisions match the previous selection rules across the input space")
    func parityWithPreviousRules() {
        for symbolCode in UInt8(0)...UInt8(4) {
            for calleeCode in UInt8(0)...UInt8(4) {
                for hasSymbol in [false, true] {
                    for sourceBacked in [false, true] {
                        for runtimeBox in [false, true] {
                            for receiverIsArray in [false, true] {
                                for argumentCount in UInt8(0)...UInt8(4) {
                                    for lambdaHasCapture in [false, true] {
                                        for hasThrownResult in [false, true] {
                                            let input = Input(
                                                symbolOperation: Operation(rawValue: symbolCode),
                                                calleeOperation: Operation(rawValue: calleeCode),
                                                hasSymbol: hasSymbol,
                                                sourceBacked: sourceBacked,
                                                runtimeBox: runtimeBox,
                                                receiverIsArray: receiverIsArray,
                                                argumentCount: argumentCount,
                                                lambdaHasCapture: lambdaHasCapture,
                                                hasThrownResult: hasThrownResult
                                            )
                                            #expect(
                                                LeanSequencePipelineRewritePlanner.plan(input) == reference(input),
                                                "input \(input)"
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @Test("A resolved Kotlin symbol wins over a mangled callee name")
    func resolvedSymbolWinsOverCallee() {
        let plan = LeanSequencePipelineRewritePlanner.plan(Input(
            symbolOperation: .takeWhile,
            calleeOperation: .dropWhile,
            hasSymbol: true,
            sourceBacked: true,
            runtimeBox: true,
            receiverIsArray: false,
            argumentCount: 3,
            lambdaHasCapture: true,
            hasThrownResult: false
        ))
        #expect(plan.operation == .takeWhile)
        #expect(plan.usesRuntimeBridge)
        #expect(plan.lambdaContext == .captured)
    }

    @Test("Count operations forward their original thrown-result slot")
    func countOperationForwardsThrownResult() {
        for operation in [Operation.take, .drop] {
            let plan = LeanSequencePipelineRewritePlanner.plan(Input(
                symbolOperation: operation,
                calleeOperation: operation,
                hasSymbol: true,
                sourceBacked: true,
                runtimeBox: true,
                receiverIsArray: false,
                argumentCount: 2,
                lambdaHasCapture: false,
                hasThrownResult: true
            ))
            #expect(plan.usesRuntimeBridge)
            #expect(plan.forwardsThrownResult)
        }
    }
}
