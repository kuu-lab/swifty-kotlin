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

    private typealias PlanCall = @convention(c) (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) -> UInt8

    private static let planCall = LeanParser.featureSymbol(
        "kswiftk_lean_property_reference_get_delegate_plan",
        as: PlanCall.self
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
        guard let receiverArity = UInt8(exactly: receiverArity),
              let call = planCall
        else { return nil }
        let result = call(
            receiverArity,
            hasParameterReceiver ? 1 : 0,
            hasCapturedReceiver ? 1 : 0,
            hasDelegateStorage ? 1 : 0,
            ownerKind.rawValue,
            hasMemberStorageOffset ? 1 : 0,
            hasStorageName ? 1 : 0
        )
        guard result != .max,
              let receiverSource = ReceiverSource(rawValue: result & 0x03),
              let delegateSource = DelegateSource(rawValue: (result >> 2) & 0x03)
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
