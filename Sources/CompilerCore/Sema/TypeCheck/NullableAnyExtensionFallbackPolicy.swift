enum NullableAnyExtensionFallbackPolicy {
    static func resultType(
        isClassNameReceiver: Bool,
        safeCall: Bool,
        hasArguments: Bool,
        hasExplicitTypeArguments: Bool,
        isExplicitCall: Bool,
        hasInvisibleCandidates: Bool,
        receiverNullable: Bool,
        member: LeanBindings.NullableAnyExtensionFallback.MemberName,
        hasApplicableNullableExtension: Bool,
        types: TypeSystem
    ) -> TypeID? {
        let input = NullableAnyExtensionFallbackInput(
            isClassNameReceiver: isClassNameReceiver,
            safeCall: safeCall,
            hasArguments: hasArguments,
            hasExplicitTypeArguments: hasExplicitTypeArguments,
            isExplicitCall: isExplicitCall,
            hasInvisibleCandidates: hasInvisibleCandidates,
            receiverNullable: receiverNullable,
            memberName: member,
            hasApplicableNullableExtension: hasApplicableNullableExtension
        )
        guard let result = LeanParser.selectNullableAnyExtensionFallback(input) else { return nil }
        return switch result.result {
        case .stringResult: types.stringType
        case .intResult: types.intType
        case .noFallback: nil
        }
    }
}
