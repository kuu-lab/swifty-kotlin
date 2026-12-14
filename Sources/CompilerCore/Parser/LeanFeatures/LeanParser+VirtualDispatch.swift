extension LeanParser {
    enum VirtualDispatchOwnerRoute: UInt8 {
        case direct, vtable, itable, extensionAccessor
    }

    enum VirtualDispatchItableRoute: UInt8 {
        case direct, registeredSlot, zeroSlot, dynamic, receiverLayout
    }

    private static let virtualDispatchOwnerBinding = VirtualDispatchOwnerScalar(resolve: resolveFeatureSymbol)
    private static let virtualDispatchVtableBinding = VirtualDispatchVtableScalar(resolve: resolveFeatureSymbol)
    private static let virtualDispatchItableBinding = VirtualDispatchItableScalar(resolve: resolveFeatureSymbol)

    static func virtualDispatchOwner(_ input: VirtualDispatchOwnerInput) -> VirtualDispatchOwnerRoute {
        requireLeanResult(virtualDispatchOwnerBinding?.call(input).flatMap { VirtualDispatchOwnerRoute(rawValue: $0.route) })
    }

    static func virtualDispatchUsesVtable(_ input: VirtualDispatchVtableInput) -> Bool {
        requireLeanResult(virtualDispatchVtableBinding?.call(input)).useVtable != 0
    }

    static func virtualDispatchItable(_ input: VirtualDispatchItableInput) -> VirtualDispatchItableRoute {
        requireLeanResult(
            virtualDispatchItableBinding?.call(input).flatMap { VirtualDispatchItableRoute(rawValue: $0.route) }
        )
    }
}
