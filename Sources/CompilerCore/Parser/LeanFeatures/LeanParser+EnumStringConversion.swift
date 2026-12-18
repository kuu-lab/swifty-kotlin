extension LeanParser {
    typealias EnumStringConversionTarget = LeanBindings.Runtime.EnumStringConversion.Target

    static func enumStringConversionTarget(
        hasClassDispatch: Bool,
        hasDirectOverride: Bool,
        hasBaseDispatch: Bool,
        hasOrdinalFallback: Bool
    ) -> EnumStringConversionTarget {
        let input = EnumStringConversionInput(
            hasClassDispatch: hasClassDispatch,
            hasDirectOverride: hasDirectOverride,
            hasBaseDispatch: hasBaseDispatch,
            hasOrdinalFallback: hasOrdinalFallback
        )
        return requireLeanResult(bindings?.scalars.enumStringConversion.call(input)?.target)
    }
}
