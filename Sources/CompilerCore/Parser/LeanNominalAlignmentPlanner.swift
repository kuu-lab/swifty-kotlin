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
        return fallback(nullabilityOk: nullabilityOk, sameSymbol: sameSymbol, reachable: reachable)
    }

    private static func fallback(nullabilityOk: Bool, sameSymbol: Bool, reachable: Bool) -> Decision {
        guard nullabilityOk else { return .reject }
        if sameSymbol { return .direct }
        if reachable { return .lifted }
        return .reject
    }
}
