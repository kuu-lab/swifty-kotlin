import Foundation

enum LeanPropertyDelegateThisRefOperation: UInt8 {
    case accessor = 0
    case provideDelegate = 1
}

enum LeanPropertyDelegateOwnerKind: UInt8, CaseIterable {
    case none = 0
    case classOwner = 1
    case interface = 2
    case object = 3
    case enumClass = 4
    case other = 5

    var isDispatchOwner: Bool {
        switch self {
        case .classOwner, .interface, .object, .enumClass: true
        case .none, .other: false
        }
    }
}

enum LeanPropertyDelegateThisRefRoute: UInt8 {
    case nullableAny = 0
    case extensionReceiver = 1
    case implicitReceiver = 2
    case ownerTypeEmptyArgs = 3
    case ownerTypeTypeParameterArgs = 4
    case dispatchReceiver = 5
}

struct LeanPropertyDelegateThisRefPlan: Equatable {
    let route: LeanPropertyDelegateThisRefRoute
    let receiverIndex: Int?
}

extension LeanParser {
    /// Subtype bits are host type-system oracle results in implicit-receiver
    /// lookup order. Lean selects the route and the first matching index;
    /// Swift remains responsible for materializing TypeIDs.
    static func propertyDelegateThisRefPlan(
        operation: LeanPropertyDelegateThisRefOperation,
        propertyIsLocal: Bool,
        hasExtensionReceiver: Bool,
        ownerKind: LeanPropertyDelegateOwnerKind,
        hasImplicitReceiver: Bool,
        receiverSubtypes: [Bool]
    ) -> LeanPropertyDelegateThisRefPlan? {
        guard let result = runScan(PropertyDelegateThisRefInput(
            receiverSubtypes: receiverSubtypes.map { $0 ? 1 : 0 },
            operation: operation.rawValue,
            propertyIsLocal: propertyIsLocal,
            hasExtensionReceiver: hasExtensionReceiver,
            ownerKind: ownerKind.rawValue,
            hasImplicitReceiver: hasImplicitReceiver
        )), result.valid == 1,
              let route = LeanPropertyDelegateThisRefRoute(rawValue: result.route)
        else {
            return nil
        }
        if route == .dispatchReceiver {
            guard result.receiverIndexPlusOne > 0,
                  result.receiverIndexPlusOne <= UInt64(receiverSubtypes.count)
            else {
                return nil
            }
            return LeanPropertyDelegateThisRefPlan(
                route: route,
                receiverIndex: Int(result.receiverIndexPlusOne - 1)
            )
        }
        guard result.receiverIndexPlusOne == 0 else { return nil }
        return LeanPropertyDelegateThisRefPlan(route: route, receiverIndex: nil)
    }
}
