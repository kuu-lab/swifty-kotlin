import Foundation

public enum LeanSequenceAccumulationRewritePlanner {
    public enum Operation: UInt8, CaseIterable, Equatable, Sendable {
        case unsupported = 0
        case reduceIndexed = 1
        case reduceIndexedOrNull = 2
    }

    public enum Action: UInt8, Equatable, Sendable {
        case notApplicable = 0
        case reduceIndexed = 1
        case reduceIndexedOrNull = 2
    }

    public enum ClosureEnvironment: UInt8, Equatable, Sendable {
        case synthesizeZero = 0
        case forwardArgument = 1
    }

    public struct Input: Equatable, Sendable {
        public let operation: Operation
        public let isTrackedRuntimeSequence: Bool
        public let argumentCount: Int

        public init(operation: Operation, isTrackedRuntimeSequence: Bool, argumentCount: Int) {
            self.operation = operation
            self.isTrackedRuntimeSequence = isTrackedRuntimeSequence
            self.argumentCount = argumentCount
        }
    }

    public struct Decision: Equatable, Sendable {
        public let action: Action
        public let closureEnvironment: ClosureEnvironment
    }

    public static func decision(_ input: Input) -> Decision? {
        guard let argumentCount = UInt8(exactly: input.argumentCount),
              let result = LeanParser.sequenceAccumulationRewriteDecision(
                  operationCode: input.operation.rawValue,
                  isTrackedRuntimeSequence: input.isTrackedRuntimeSequence ? 1 : 0,
                  argumentCount: argumentCount
              ),
              let action = Action(rawValue: result.action),
              let closureEnvironment = ClosureEnvironment(rawValue: result.closureEnvironment)
        else { return nil }
        return Decision(action: action, closureEnvironment: closureEnvironment)
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}
