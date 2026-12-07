extension LeanParser {
    private static let enumEntriesRewriteBinding = EnumEntriesRewriteScalar(resolve: resolveFeatureSymbol)

    static func isEnumEntriesRewriteEligible(isProperty: Bool, hasEntriesName: Bool, isSynthetic: Bool) -> Bool {
        let input = EnumEntriesRewriteInput(
            isProperty: isProperty ? 1 : 0,
            hasEntriesName: hasEntriesName ? 1 : 0,
            isSynthetic: isSynthetic ? 1 : 0
        )
        return requireLeanResult(enumEntriesRewriteBinding?.call(input)).eligible == 1
    }
}
