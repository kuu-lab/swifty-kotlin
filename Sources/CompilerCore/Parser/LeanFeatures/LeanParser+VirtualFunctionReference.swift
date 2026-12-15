enum VirtualFunctionReferenceOwnerKind: UInt8, Equatable {
    case none = 0
    case classType = 1
    case interfaceType = 2
    case enumClass = 3
    case other = 4
}

struct VirtualFunctionReferenceFacts {
    var targetIsFunction: Bool
    var hasSignature: Bool
    var contextFree: Bool
    var hasNoExtensionReceiver: Bool
    var hasOwnerReceiverType: Bool
    var ownerKind: VirtualFunctionReferenceOwnerKind
    var parameterCountMatches: Bool
    var ownerIsSyntheticOrImported: Bool
    var isAddMember: Bool
    var hasSingleValueParameter: Bool
    var returnsBoolean: Bool
    var runtimeBackedListMemberAvailable: Bool
    var enumDispatchHelperAvailable: Bool
    var virtualDispatchAvailable: Bool
}

extension LeanParser {
    enum VirtualFunctionReferencePlan: UInt8 {
        case ineligible = 0
        case runtimeBackedList = 1
        case enumEntryDispatch = 2
        case virtualDispatch = 3
    }

    private static let virtualFunctionReferenceScalarBinding = VirtualFunctionReferenceScalar(
        resolve: resolveFeatureSymbol
    )

    static func virtualFunctionReferencePlan(
        _ facts: VirtualFunctionReferenceFacts
    ) -> VirtualFunctionReferencePlan? {
        guard let result = virtualFunctionReferenceScalarBinding?.call(VirtualFunctionReferenceInput(
            targetIsFunction: facts.targetIsFunction ? 1 : 0,
            hasSignature: facts.hasSignature ? 1 : 0,
            contextFree: facts.contextFree ? 1 : 0,
            hasNoExtensionReceiver: facts.hasNoExtensionReceiver ? 1 : 0,
            hasOwnerReceiverType: facts.hasOwnerReceiverType ? 1 : 0,
            ownerKind: facts.ownerKind.rawValue,
            parameterCountMatches: facts.parameterCountMatches ? 1 : 0,
            ownerIsSyntheticOrImported: facts.ownerIsSyntheticOrImported ? 1 : 0,
            isAddMember: facts.isAddMember ? 1 : 0,
            hasSingleValueParameter: facts.hasSingleValueParameter ? 1 : 0,
            returnsBoolean: facts.returnsBoolean ? 1 : 0,
            runtimeBackedListMemberAvailable: facts.runtimeBackedListMemberAvailable ? 1 : 0,
            enumDispatchHelperAvailable: facts.enumDispatchHelperAvailable ? 1 : 0,
            virtualDispatchAvailable: facts.virtualDispatchAvailable ? 1 : 0
        )) else { return nil }
        return VirtualFunctionReferencePlan(rawValue: result.planCode)
    }
}
