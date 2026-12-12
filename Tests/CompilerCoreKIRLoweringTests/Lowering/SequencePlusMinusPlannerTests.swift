#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("Sequence plus/minus rewrite planner")
struct SequencePlusMinusPlannerTests {
    private typealias Planner = LeanSequencePlusMinusRewritePlanner

    private func expectedAction(
        operation: Planner.Operation,
        receiverIsTracked: Bool,
        argument: Planner.Argument
    ) -> Planner.Action {
        guard receiverIsTracked else { return .notApplicable }
        switch operation {
        case .plus:
            switch argument {
            case .sequence, .list, .array:
                return .plusCollection
            case .set:
                return .preserveSourceCall
            case .element, .map:
                return .plusSingleElement
            }
        case .plusElement:
            return .plusElement
        case .minus:
            switch argument {
            case .sequence, .list, .array, .set:
                return .preserveSourceCall
            case .element, .map:
                return .minusElement
            }
        case .minusElement:
            return .minusElement
        }
    }

    @Test("Lean decisions cover every receiver, operation, argument and result shape")
    func decisionsCoverEveryInputCombination() {
        for receiverIsTracked in [false, true] {
            for operation in Planner.Operation.allCases {
                for argument in Planner.Argument.allCases {
                    for hasResult in [false, true] {
                        let plan = Planner.decide(
                            operation: operation,
                            receiverIsTracked: receiverIsTracked,
                            argument: argument,
                            hasResult: hasResult
                        )
                        let action = expectedAction(
                            operation: operation,
                            receiverIsTracked: receiverIsTracked,
                            argument: argument
                        )
                        #expect(plan.action == action)
                        #expect(plan.tracksSequenceResult == (hasResult && action != .notApplicable && action != .preserveSourceCall))
                    }
                }
            }
        }
    }

    @Test("Set collection calls fall back while Map inputs stay elements")
    func setAndMapOverloadsRemainDistinct() {
        #expect(Planner.decide(
            operation: .plus, receiverIsTracked: true, argument: .set, hasResult: true
        ).action == .preserveSourceCall)
        #expect(Planner.decide(
            operation: .minus, receiverIsTracked: true, argument: .set, hasResult: true
        ).action == .preserveSourceCall)
        #expect(Planner.decide(
            operation: .plus, receiverIsTracked: true, argument: .map, hasResult: true
        ).action == .plusSingleElement)
        #expect(Planner.decide(
            operation: .minus, receiverIsTracked: true, argument: .map, hasResult: true
        ).action == .minusElement)
    }
}
#endif
