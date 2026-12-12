import Foundation

enum FlowCollectInvocationKind: UInt64 {
    case directCollect = 0
    case directCollectLatest = 1
    case runtimeCollect = 2
    case runtimeCollectLatest = 3
    case memberCollect = 4
    case memberCollectLatest = 5
}

enum FlowCollectTarget: UInt64 {
    case unchanged = 0
    case collect = 1
    case collectLatest = 2
}

enum FlowCollectArgumentLayout: UInt64 {
    case unchanged = 0
    case appendEnvironment = 1
    case preserveArguments = 2
    case receiverAndDefaultEnvironment = 3
}

struct FlowCollectRoutePlan: Equatable {
    let target: FlowCollectTarget
    let argumentLayout: FlowCollectArgumentLayout

    var shouldRewrite: Bool { target != .unchanged }
}

enum LeanFlowCollectRoutingPlanner {
    static func plan(
        kind: FlowCollectInvocationKind,
        argumentCount: Int,
        hasFlowHandle: Bool,
        hasRealDeclaration: Bool
    ) -> FlowCollectRoutePlan {
        guard argumentCount >= 0,
              let result = LeanParser.flowCollectRouting(FlowCollectRoutingInput(
                  operation: kind.rawValue,
                  argumentCount: UInt64(argumentCount),
                  hasFlowHandle: hasFlowHandle,
                  hasRealDeclaration: hasRealDeclaration
              )),
              let target = FlowCollectTarget(rawValue: result.target),
              let argumentLayout = FlowCollectArgumentLayout(rawValue: result.argumentLayout)
        else {
            preconditionFailure("Flow collect routing planner did not return a valid result")
        }
        return FlowCollectRoutePlan(target: target, argumentLayout: argumentLayout)
    }
}
