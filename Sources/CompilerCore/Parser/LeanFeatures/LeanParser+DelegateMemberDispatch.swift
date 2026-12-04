struct DelegateMemberDispatchPlan {
    enum Resolution: UInt8, CaseIterable {
        case direct
        case pending
        case virtual
    }

    enum Route: UInt8 {
        case direct
        case knownInterfaceSlot
        case resolveVirtual
        case resolvedVirtual
    }

    enum ArgumentGroup: UInt64 {
        case captures
        case dispatchReceiver
        case delegateReceiver
        case extraArguments
    }

    let route: Route
    let usesDispatchReceiver: Bool
    let argumentGroups: [ArgumentGroup]
}

extension LeanParser {
    static func delegateMemberDispatchPlan(
        knownInterfaceSlot: Bool,
        hasDispatchReceiver: Bool,
        resolution: DelegateMemberDispatchPlan.Resolution
    ) -> DelegateMemberDispatchPlan {
        let input = DelegateMemberDispatchInput(
            knownInterfaceSlot: knownInterfaceSlot,
            hasDispatchReceiver: hasDispatchReceiver,
            resolution: resolution.rawValue
        )
        let result = requireLeanResult(runScan(input))
        return DelegateMemberDispatchPlan(
            route: requireLeanResult(DelegateMemberDispatchPlan.Route(rawValue: result.route)),
            usesDispatchReceiver: result.usesDispatchReceiver,
            argumentGroups: result.argumentGroups.map {
                requireLeanResult(DelegateMemberDispatchPlan.ArgumentGroup(rawValue: $0))
            }
        )
    }
}
