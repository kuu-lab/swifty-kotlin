import Foundation

public enum LeanVirtualCallABIPlanner {
    public struct Evidence: Equatable {
        public let typeLoweringAvailable: Bool
        public let dispatchIsVTable: Bool
        public let getterArityOne: Bool
        public let declaredPropertyAggregateResult: Bool?
        public let declaredFunctionAggregateResult: Bool?
        public let callSiteResultIsAggregate: Bool
        public let receiverThrowableMessageSlotMatches: Bool
        public let symbolThrowableMessageSlotMatches: Bool
        public let receiverAnyToStringSlotMatches: Bool
        public let symbolIsAnyToString: Bool
        public let ownerAnyToStringSlotMatches: Bool

        public init(
            typeLoweringAvailable: Bool,
            dispatchIsVTable: Bool,
            getterArityOne: Bool,
            declaredPropertyAggregateResult: Bool? = nil,
            declaredFunctionAggregateResult: Bool? = nil,
            callSiteResultIsAggregate: Bool = false,
            receiverThrowableMessageSlotMatches: Bool = false,
            symbolThrowableMessageSlotMatches: Bool = false,
            receiverAnyToStringSlotMatches: Bool = false,
            symbolIsAnyToString: Bool = false,
            ownerAnyToStringSlotMatches: Bool = false
        ) {
            self.typeLoweringAvailable = typeLoweringAvailable
            self.dispatchIsVTable = dispatchIsVTable
            self.getterArityOne = getterArityOne
            self.declaredPropertyAggregateResult = declaredPropertyAggregateResult
            self.declaredFunctionAggregateResult = declaredFunctionAggregateResult
            self.callSiteResultIsAggregate = callSiteResultIsAggregate
            self.receiverThrowableMessageSlotMatches = receiverThrowableMessageSlotMatches
            self.symbolThrowableMessageSlotMatches = symbolThrowableMessageSlotMatches
            self.receiverAnyToStringSlotMatches = receiverAnyToStringSlotMatches
            self.symbolIsAnyToString = symbolIsAnyToString
            self.ownerAnyToStringSlotMatches = ownerAnyToStringSlotMatches
        }
    }

    public struct Decision: Equatable {
        public let declaredAggregateResult: Bool?
        public let isThrowableMessageVirtualGetter: Bool
        public let isAnyToStringRawABISlot: Bool
        public let returnsAggregate: Bool
    }

    public static func decide(_ evidence: Evidence) -> Decision {
        guard let decision = LeanParser.virtualCallABIDecision(evidence) else {
            preconditionFailure("LeanVirtualCallABIPlanner did not return a valid result")
        }
        return decision
    }
}
