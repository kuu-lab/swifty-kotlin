enum DelegateHandleOwnerKind: UInt64 {
    case topLevel = 0
    case classOwner = 1
    case interfaceOwner = 2
    case objectOwner = 3
    case enumClassOwner = 4
    case other = 5

    init(symbolKind: SymbolKind?) {
        guard let symbolKind else {
            self = .topLevel
            return
        }
        switch symbolKind {
        case .class:
            self = .classOwner
        case .interface:
            self = .interfaceOwner
        case .object:
            self = .objectOwner
        case .enumClass:
            self = .enumClassOwner
        default:
            self = .other
        }
    }
}

enum DelegateHandleStoragePlan: UInt64 {
    case global = 0
    case dispatchReceiverField = 1
    case implicitReceiverField = 2
    case enumPropertyHelper = 3

    static func fallback(
        ownerKind: DelegateHandleOwnerKind,
        isObjectLiteralProperty: Bool,
        hasFieldOffset: Bool,
        hasDispatchReceiver: Bool,
        hasImplicitReceiver: Bool,
        hasEnumStorageName: Bool
    ) -> Self {
        if ownerKind == .enumClassOwner, hasImplicitReceiver, hasEnumStorageName {
            return .enumPropertyHelper
        }
        let ownerStoresInInstanceField = switch ownerKind {
        case .classOwner, .interfaceOwner:
            true
        case .objectOwner:
            isObjectLiteralProperty
        default:
            false
        }
        if hasFieldOffset, ownerStoresInInstanceField {
            if hasDispatchReceiver { return .dispatchReceiverField }
            if hasImplicitReceiver { return .implicitReceiverField }
        }
        return .global
    }
}

extension LeanParser {
    static func delegateHandleStoragePlans(
        _ inputs: [DelegateHandleStoragePlanInput]
    ) -> [DelegateHandleStoragePlan]? {
        guard let results = runWordBatch(inputs), results.count == inputs.count else { return nil }
        let plans = results.compactMap { DelegateHandleStoragePlan(rawValue: $0.plan) }
        return plans.count == results.count ? plans : nil
    }

    static func delegateHandleStoragePlan(
        ownerKind: DelegateHandleOwnerKind,
        isObjectLiteralProperty: Bool,
        hasFieldOffset: Bool,
        hasDispatchReceiver: Bool,
        hasImplicitReceiver: Bool,
        hasEnumStorageName: Bool
    ) -> DelegateHandleStoragePlan? {
        let input = DelegateHandleStoragePlanInput(
            ownerKind: ownerKind.rawValue,
            isObjectLiteralProperty: isObjectLiteralProperty,
            hasFieldOffset: hasFieldOffset,
            hasDispatchReceiver: hasDispatchReceiver,
            hasImplicitReceiver: hasImplicitReceiver,
            hasEnumStorageName: hasEnumStorageName
        )
        return delegateHandleStoragePlans([input])?.first
    }
}
