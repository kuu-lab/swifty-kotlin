import Foundation

public enum LeanSafeMemberCallPlanner {
    public enum Strategy: UInt64 {
        case lateinitIsInitialized = 0
        case scopeFunction = 1
        case constFold = 2
        case defaultDispatch = 3
    }

    public static func decide(
        isLateinitForm: Bool,
        isScopeFunction: Bool,
        hasNoArgs: Bool,
        isConstCallee: Bool,
        receiverNonNullable: Bool
    ) -> Strategy {
        var flags: UInt64 = 0
        if isLateinitForm { flags += 1 }
        if isScopeFunction { flags += 2 }
        if hasNoArgs { flags += 4 }
        if isConstCallee { flags += 8 }
        if receiverNonNullable { flags += 16 }
        if let raw = LeanParser.safeMemberCallStrategy(flags: flags),
           let strategy = Strategy(rawValue: raw) {
            return strategy
        }
        preconditionFailure("LeanSafeMemberCallPlanner did not return a valid result")
    }
}
