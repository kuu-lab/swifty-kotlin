enum NullableAnyExtensionFallbackPolicy {
    static func resultType(
        isClassNameReceiver: Bool,
        safeCall: Bool,
        hasArguments: Bool,
        hasExplicitTypeArguments: Bool,
        isExplicitCall: Bool,
        hasInvisibleCandidates: Bool,
        receiverNullable: Bool,
        memberName: String,
        hasApplicableNullableExtension: Bool,
        types: TypeSystem
    ) -> TypeID? {
        let memberNameTag: UInt8 = switch memberName {
        case "toString": 1
        case "hashCode": 2
        default: 0
        }
        let input = NullableAnyExtensionFallbackInput(
            isClassNameReceiver: isClassNameReceiver ? 1 : 0,
            safeCall: safeCall ? 1 : 0,
            hasArguments: hasArguments ? 1 : 0,
            hasExplicitTypeArguments: hasExplicitTypeArguments ? 1 : 0,
            isExplicitCall: isExplicitCall ? 1 : 0,
            hasInvisibleCandidates: hasInvisibleCandidates ? 1 : 0,
            receiverNullable: receiverNullable ? 1 : 0,
            memberNameTag: memberNameTag,
            hasApplicableNullableExtension: hasApplicableNullableExtension ? 1 : 0
        )
        guard let result = LeanParser.selectNullableAnyExtensionFallback(input) else { return nil }
        return switch result.tag {
        case 1: types.stringType
        case 2: types.intType
        default: nil
        }
    }
}
