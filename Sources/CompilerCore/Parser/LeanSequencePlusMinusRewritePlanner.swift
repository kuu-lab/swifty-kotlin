public enum LeanSequencePlusMinusRewritePlanner {
    public enum Operation: UInt8, CaseIterable, Sendable {
        case plus
        case plusElement
        case minus
        case minusElement
    }

    public enum Argument: UInt8, CaseIterable, Sendable {
        case element
        case sequence
        case list
        case array
        case set
        case map
    }

    public enum Action: UInt8, CaseIterable, Sendable {
        case notApplicable
        case plusCollection
        case plusSingleElement
        case plusElement
        case minusElement
        case preserveSourceCall
    }

    public struct Plan: Equatable, Sendable {
        public let action: Action
        public let tracksSequenceResult: Bool

        fileprivate init(action: Action, tracksSequenceResult: Bool) {
            self.action = action
            self.tracksSequenceResult = tracksSequenceResult
        }
    }

    public static func decide(
        operation: Operation,
        receiverIsTracked: Bool,
        argument: Argument,
        hasResult: Bool
    ) -> Plan {
        guard let result = LeanParser.sequencePlusMinusRewriteDecision(
            operation: operation.rawValue,
            receiverIsTracked: receiverIsTracked ? 1 : 0,
            argument: argument.rawValue,
            hasResult: hasResult ? 1 : 0
        ), let action = Action(rawValue: result.action) else {
            preconditionFailure("LeanSequencePlusMinusRewritePlanner did not return a valid result")
        }
        return Plan(action: action, tracksSequenceResult: result.tracksSequenceResult != 0)
    }
}
