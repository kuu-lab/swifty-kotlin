extension LeanParser {
    enum EnumStringConversionTarget: UInt8 {
        case unchanged = 0
        case classDispatch = 1
        case directOverride = 2
        case baseDispatch = 3
        case ordinalFallback = 4
    }

    static func enumStringConversionTarget(
        hasClassDispatch: Bool,
        hasDirectOverride: Bool,
        hasBaseDispatch: Bool,
        hasOrdinalFallback: Bool
    ) -> EnumStringConversionTarget {
        let input = EnumStringConversionInput(
            hasClassDispatch: hasClassDispatch ? 1 : 0,
            hasDirectOverride: hasDirectOverride ? 1 : 0,
            hasBaseDispatch: hasBaseDispatch ? 1 : 0,
            hasOrdinalFallback: hasOrdinalFallback ? 1 : 0
        )
        return requireLeanResult(bindings?.scalars.enumStringConversion.call(input).flatMap {
            EnumStringConversionTarget(rawValue: $0.target)
        })
    }
}
