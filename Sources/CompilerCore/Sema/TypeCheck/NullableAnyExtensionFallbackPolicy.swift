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
        let member: LeanBindings.NullableAnyExtensionFallback.MemberName = switch memberName {
        case "toString": .toString
        case "hashCode": .hashCode
        default: .other
        }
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
