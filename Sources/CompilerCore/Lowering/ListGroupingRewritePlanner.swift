enum ListGroupingRewriteCallee: UInt8 {
    case groupBy = 1
    case associateBy = 2
}

enum ListGroupingRewriteTarget: UInt8, Equatable {
    case groupBy = 1
    case groupByTransform = 2
    case associateBy = 3
    case associateByTransform = 4
}

enum ListGroupingRewriteArgument: Equatable {
    case source(Int)
    case zero
}

enum ListGroupingRewritePostCallStep: UInt8, Equatable {
    case trackDestinationAsMap = 1
    case trackCallResultAsMap = 2
    case copyToDestination = 3
}

struct ListGroupingRewritePlan {
    let target: ListGroupingRewriteTarget
    let arguments: [ListGroupingRewriteArgument]
    let resultKind: CollectionLiteralLoweringSupport.CollectionRewriteTrackedResult
    let postCallSteps: [ListGroupingRewritePostCallStep]

    static func make(
        callee: ListGroupingRewriteCallee,
        argumentCount: Int,
        receiverIsList: Bool,
        hasDestination: Bool
    ) -> ListGroupingRewritePlan? {
        guard let argumentCount = UInt8(exactly: argumentCount) else { return nil }
        let output = requireLeanResult(LeanParser.listGroupingRewritePlan(ListGroupingRewriteInput(
            callee: callee.rawValue,
            argumentCount: argumentCount,
            receiverIsList: receiverIsList ? 1 : 0,
            hasDestination: hasDestination ? 1 : 0
        )))
        let rawPlan = output.plan
        func threeBits(at shift: UInt32) -> UInt8 {
            UInt8(truncatingIfNeeded: (rawPlan >> shift) & 0b111)
        }
        func twoBits(at shift: UInt32) -> UInt8 {
            UInt8(truncatingIfNeeded: (rawPlan >> shift) & 0b11)
        }
        let targetValue = threeBits(at: 0)
        guard targetValue != 0 else { return nil }
        guard let target = ListGroupingRewriteTarget(rawValue: targetValue) else {
            preconditionFailure("Lean returned an unknown List grouping rewrite target")
        }

        let outputArgumentCount = Int(threeBits(at: 3))
        guard outputArgumentCount == 3 || outputArgumentCount == 5 else {
            preconditionFailure("Lean returned an unsupported List grouping argument count")
        }
        let sourceIndices = (0..<outputArgumentCount).map { index in
            threeBits(at: UInt32(6 + index * 3))
        }
        let arguments = sourceIndices.map { index -> ListGroupingRewriteArgument in
            if index == 7 {
                return .zero
            }
            guard index < argumentCount else {
                preconditionFailure("Lean returned an out-of-range List grouping argument index")
            }
            return .source(Int(index))
        }
        guard twoBits(at: 21) == 1 else {
            preconditionFailure("Lean returned an unknown List grouping result kind")
        }
        let postCallStepCount = Int(threeBits(at: 23))
        guard postCallStepCount <= 3 else {
            preconditionFailure("Lean returned too many List grouping post-call steps")
        }
        let postCallSteps = [
            twoBits(at: 26),
            twoBits(at: 28),
            twoBits(at: 30),
        ].prefix(postCallStepCount).map { rawValue -> ListGroupingRewritePostCallStep in
            guard let step = ListGroupingRewritePostCallStep(rawValue: rawValue) else {
                preconditionFailure("Lean returned an unknown List grouping post-call step")
            }
            return step
        }

        return ListGroupingRewritePlan(
            target: target,
            arguments: arguments,
            resultKind: .map,
            postCallSteps: postCallSteps
        )
    }
}
