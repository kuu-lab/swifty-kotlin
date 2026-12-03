import Foundation

public enum LeanNominalAlignmentPlanner {
    public enum Decision: UInt64 {
        case reject = 0
        case direct = 1
        case lifted = 2
    }

    public static func decide(nullabilityOk: Bool, sameSymbol: Bool, reachable: Bool) -> Decision {
        if let tag = LeanParser.nominalAlignmentDecision(
            nullabilityOk: nullabilityOk ? 1 : 0, sameSymbol: sameSymbol ? 1 : 0, reachable: reachable ? 1 : 0
        ), let decision = Decision(rawValue: UInt64(tag)) {
            return decision
        }
        preconditionFailure("LeanNominalAlignmentPlanner did not return a valid result")
    }
}
