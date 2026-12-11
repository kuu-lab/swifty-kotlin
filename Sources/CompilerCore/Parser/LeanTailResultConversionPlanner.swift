public enum LeanTailResultConversionPlanner {
    public enum CallRoute: UInt8, Equatable {
        case reject = 0
        case suspendedToken = 1
        case forwardDerivedResult = 2
    }

    public static func leanRoute(
        forCalleeName name: String,
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> CallRoute? {
        guard let route = LeanParser.tailResultConversionRoute(
            bytes: [UInt8](name.utf8),
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        ) else { return nil }
        return CallRoute(rawValue: route)
    }

    public static func fallbackRoute(
        forCalleeName name: String,
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> CallRoute {
        guard !isVirtual, !hasSymbol, !isSuspendCall else { return .reject }
        if name == "kk_coroutine_suspended" { return .suspendedToken }
        let isConversion = name.hasPrefix("kk_op_cast")
            || name.hasPrefix("kk_unbox")
            || name.hasPrefix("kk_box")
            || name.hasPrefix("kk_int_narrow")
            || name.hasPrefix("kk_long_narrow")
        return isConversion && hasDerivedArgument && hasResult ? .forwardDerivedResult : .reject
    }

    public static func routeWithFallback(
        forCalleeName name: String,
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> CallRoute {
        leanRoute(
            forCalleeName: name,
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        ) ?? fallbackRoute(
            forCalleeName: name,
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        )
    }
}
