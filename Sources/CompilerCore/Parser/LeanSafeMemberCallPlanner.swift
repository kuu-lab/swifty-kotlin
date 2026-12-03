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
        if let tag = LeanParser.safeMemberCallStrategy(
            lateinitForm: isLateinitForm ? 1 : 0, scopeFunction: isScopeFunction ? 1 : 0,
            noArgs: hasNoArgs ? 1 : 0, constCallee: isConstCallee ? 1 : 0,
            receiverNonNullable: receiverNonNullable ? 1 : 0
        ), let strategy = Strategy(rawValue: UInt64(tag)) {
            return strategy
        }
        return fallback(
            isLateinitForm: isLateinitForm,
            isScopeFunction: isScopeFunction,
            hasNoArgs: hasNoArgs,
            isConstCallee: isConstCallee,
            receiverNonNullable: receiverNonNullable
        )
    }

    private static func fallback(
        isLateinitForm: Bool,
        isScopeFunction: Bool,
        hasNoArgs: Bool,
        isConstCallee: Bool,
        receiverNonNullable: Bool
    ) -> Strategy {
        if isLateinitForm { return .lateinitIsInitialized }
        if isScopeFunction { return .scopeFunction }
        if hasNoArgs && isConstCallee && receiverNonNullable { return .constFold }
        return .defaultDispatch
    }
}
