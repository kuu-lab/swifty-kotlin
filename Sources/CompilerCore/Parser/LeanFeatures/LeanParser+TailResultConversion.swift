extension LeanParser {
    static func tailResultConversionRoute(
        bytes: [UInt8],
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> UInt8? {
        runScan(TailResultConversionInput(
            bytes: bytes,
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        ))?.route
    }
}
