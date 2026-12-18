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
    typealias VirtualFunctionReferencePlan = LeanBindings.VirtualFunctionReference.Plan

    private static let virtualFunctionReferenceScalarBinding = VirtualFunctionReferenceScalar(
        resolve: resolveFeatureSymbol
    )

    static func virtualFunctionReferencePlan(
        _ facts: VirtualFunctionReferenceFacts
    ) -> VirtualFunctionReferencePlan? {
        let ownerKind: LeanBindings.VirtualFunctionReference.OwnerKind = switch facts.ownerKind {
        case .none: .unavailable
        case .classType: .classType
        case .interfaceType: .interfaceType
        case .enumClass: .enumClass
        case .other: .other
        }
        return virtualFunctionReferenceScalarBinding?.call(VirtualFunctionReferenceInput(
            targetIsFunction: facts.targetIsFunction,
            hasSignature: facts.hasSignature,
            contextFree: facts.contextFree,
            hasNoExtensionReceiver: facts.hasNoExtensionReceiver,
            hasOwnerReceiverType: facts.hasOwnerReceiverType,
            ownerKind: ownerKind,
            parameterCountMatches: facts.parameterCountMatches,
            ownerIsSyntheticOrImported: facts.ownerIsSyntheticOrImported,
            isAddMember: facts.isAddMember,
            hasSingleValueParameter: facts.hasSingleValueParameter,
            returnsBoolean: facts.returnsBoolean,
            runtimeBackedListMemberAvailable: facts.runtimeBackedListMemberAvailable,
            enumDispatchHelperAvailable: facts.enumDispatchHelperAvailable,
            virtualDispatchAvailable: facts.virtualDispatchAvailable
        ))?.plan
    }
}
