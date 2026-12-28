import Foundation

enum LeanPropertyReferenceGetDelegatePlanner {
    typealias ReceiverSource = LeanBindings.PropertyReferenceReceiverSource
    typealias DelegateSource = LeanBindings.PropertyReferenceDelegateSource

    enum OwnerKind: UInt8 {
        case other
        case classOwner
        case interface
        case enumClass
    }

    struct Decision: Equatable {
        let receiverSource: ReceiverSource
        let delegateSource: DelegateSource
    }

    private static let binding = PropertyReferenceGetDelegatePlanFFIScalar(
        resolve: LeanParser.resolveFeatureSymbol
    )

    static func decision(
        receiverArity: Int,
        hasParameterReceiver: Bool,
        hasCapturedReceiver: Bool,
        hasDelegateStorage: Bool,
        ownerKind: OwnerKind,
        hasMemberStorageOffset: Bool,
        hasStorageName: Bool
    ) -> Decision? {
        guard let receiverArity = UInt8(exactly: receiverArity) else { return nil }
        let input = PropertyReferenceGetDelegatePlanFFIInput(
            receiverArity: receiverArity,
            hasParameterReceiver: hasParameterReceiver,
            hasCapturedReceiver: hasCapturedReceiver,
            hasDelegateStorage: hasDelegateStorage,
            ownerKind: ownerKind.rawValue,
            hasMemberStorageOffset: hasMemberStorageOffset,
            hasStorageName: hasStorageName
        )
        guard let result = binding?.call(input), result.valid else { return nil }
        return Decision(receiverSource: result.receiverSource, delegateSource: result.delegateSource)
    }

    static func authoritativeDecision(
        receiverArity: Int,
        hasParameterReceiver: Bool,
        hasCapturedReceiver: Bool,
        hasDelegateStorage: Bool,
        ownerKind: OwnerKind,
        hasMemberStorageOffset: Bool,
        hasStorageName: Bool
    ) -> Decision {
        requireLeanResult(decision(
            receiverArity: receiverArity,
            hasParameterReceiver: hasParameterReceiver,
            hasCapturedReceiver: hasCapturedReceiver,
            hasDelegateStorage: hasDelegateStorage,
            ownerKind: ownerKind,
            hasMemberStorageOffset: hasMemberStorageOffset,
            hasStorageName: hasStorageName
        ))
    }
}
