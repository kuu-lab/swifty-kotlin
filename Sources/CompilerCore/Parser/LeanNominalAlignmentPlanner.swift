import Foundation

public enum LeanNominalAlignmentPlanner {
    public enum Decision: UInt64 {
        case reject = 0
        case direct = 1
        case lifted = 2
    }

    public static func decide(nullabilityOk: Bool, sameSymbol: Bool, reachable: Bool) -> Decision {
        var flags: UInt64 = 0
        if nullabilityOk { flags += 1 }
        if sameSymbol { flags += 2 }
        if reachable { flags += 4 }
        if let raw = LeanParser.nominalAlignmentDecision(flags: flags),
           let decision = Decision(rawValue: raw) {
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
