import Foundation

enum LeanPropertyReferenceGetDelegatePlanner {
    enum ReceiverSource: UInt8 {
        case none
        case parameter
        case capture
    }

    enum DelegateSource: UInt8 {
        case null
        case memberField
        case enumAccessor
        case globalStorage
    }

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
        guard let result = binding?.call(input), result.valid,
              let receiverSource = ReceiverSource(rawValue: result.receiverSource.rawValue),
              let delegateSource = DelegateSource(rawValue: result.delegateSource.rawValue)
        else { return nil }
        return Decision(receiverSource: receiverSource, delegateSource: delegateSource)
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
