import Foundation

public enum LeanChannelReceiveCallPlanner {
    public struct Plan: OptionSet, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        public static let appendContinuationPlaceholder = Plan(rawValue: 1 << 0)
        public static let appendOutValueSlot = Plan(rawValue: 1 << 1)
        public static let appendOutThrownArgument = Plan(rawValue: 1 << 2)
        public static let allocateOutThrownSlot = Plan(rawValue: 1 << 3)
    }

    public static func plan(argumentCount: Int, usesThrownChannel: Bool) -> Plan {
        guard let result = LeanParser.channelReceiveCallPlan(
            argumentCount: argumentCount,
            usesThrownChannel: usesThrownChannel
        ) else {
            preconditionFailure("Lean channel receive call planner is unavailable")
        }
        var plan: Plan = []
        if result.appendContinuationPlaceholder { plan.insert(.appendContinuationPlaceholder) }
        if result.appendOutValueSlot { plan.insert(.appendOutValueSlot) }
        if result.appendOutThrownArgument { plan.insert(.appendOutThrownArgument) }
        if result.allocateOutThrownSlot { plan.insert(.allocateOutThrownSlot) }
        return plan
    }
}
