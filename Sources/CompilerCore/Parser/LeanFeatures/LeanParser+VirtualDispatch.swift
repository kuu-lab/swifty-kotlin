extension LeanParser {
    typealias VirtualDispatchOwnerRoute = LeanBindings.VirtualDispatch.OwnerRoute
    typealias VirtualDispatchItableRoute = LeanBindings.VirtualDispatch.ItableRoute

    private static let virtualDispatchOwnerBinding = VirtualDispatchOwnerScalar(resolve: resolveFeatureSymbol)
    private static let virtualDispatchVtableBinding = VirtualDispatchVtableScalar(resolve: resolveFeatureSymbol)
    private static let virtualDispatchItableBinding = VirtualDispatchItableScalar(resolve: resolveFeatureSymbol)

    static func virtualDispatchOwner(_ input: VirtualDispatchOwnerInput) -> VirtualDispatchOwnerRoute {
        requireLeanResult(virtualDispatchOwnerBinding?.call(input)?.route)
    }

    static func virtualDispatchUsesVtable(_ input: VirtualDispatchVtableInput) -> Bool {
        requireLeanResult(virtualDispatchVtableBinding?.call(input)).useVtable != 0
    }

    static func virtualDispatchItable(_ input: VirtualDispatchItableInput) -> VirtualDispatchItableRoute {
        requireLeanResult(virtualDispatchItableBinding?.call(input)?.route)
    }
}
