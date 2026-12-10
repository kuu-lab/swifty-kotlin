import Foundation

public enum LeanComparableCharCompareToPlanner {
    public enum ReceiverShape: UInt64, Equatable, Sendable {
        case other = 0
        case directName = 1
        case nullAssertedName = 2
    }

    public enum Route: UInt64, Equatable, Sendable {
        case fallback = 0
        case directPrimitiveCompare = 1
        case nullMergedPrimitiveCompare = 2
    }

    public struct Input: Equatable, Sendable {
        public var singleArgument: Bool
        public var compareToName: Bool
        public var knownComparableCallee: Bool
        public var receiverShape: ReceiverShape
        public var receiverNonEscaping: Bool
        public var safeCall: Bool
        public var receiverNullable: Bool

        public init(
            singleArgument: Bool,
            compareToName: Bool,
            knownComparableCallee: Bool,
            receiverShape: ReceiverShape,
            receiverNonEscaping: Bool,
            safeCall: Bool,
            receiverNullable: Bool
        ) {
            self.singleArgument = singleArgument
            self.compareToName = compareToName
            self.knownComparableCallee = knownComparableCallee
            self.receiverShape = receiverShape
            self.receiverNonEscaping = receiverNonEscaping
            self.safeCall = safeCall
            self.receiverNullable = receiverNullable
        }
    }

    public struct Decision: Equatable, Sendable {
        public let route: Route
        public let unwrapsReceiver: Bool
        public let usesNullableResult: Bool
        public let defersArgumentEvaluation: Bool
    }

    public static func decision(_ input: Input) -> Decision? {
        guard let encoded = LeanParser.comparableCharCompareToDecision(
            singleArgument: input.singleArgument ? 1 : 0,
            compareToName: input.compareToName ? 1 : 0,
            knownComparableCallee: input.knownComparableCallee ? 1 : 0,
            receiverShape: UInt8(input.receiverShape.rawValue),
            receiverNonEscaping: input.receiverNonEscaping ? 1 : 0,
            safeCall: input.safeCall ? 1 : 0,
            receiverNullable: input.receiverNullable ? 1 : 0
        ), let route = Route(rawValue: UInt64(encoded.route)) else {
            return nil
        }
        return Decision(
            route: route,
            unwrapsReceiver: encoded.unwrapReceiver != 0,
            usesNullableResult: encoded.nullableResult != 0,
            defersArgumentEvaluation: encoded.deferArgument != 0
        )
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}
