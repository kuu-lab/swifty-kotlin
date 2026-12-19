package enum LeanWasmVirtualCallPlanner {
    package enum Plan: Equatable {
        case vtable(slot: Int)
        case fixedItable(interfaceSlot: Int, methodSlot: Int)
        case dynamicItable(interfaceTypeID: Int64, methodSlot: Int)
        case lazyHelper(String)
    }

    private static let binding = WasmVirtualCallPlanScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func plan(
        _ dispatch: KIRDispatchKind,
        argumentCount: Int,
        lazyTypeID: Int64
    ) -> Plan? {
        let (kind, location, methodSlot): (UInt8, Int64, Int) = switch dispatch {
        case let .vtable(slot): (0, Int64(slot), 0)
        case let .itable(interfaceSlot, methodSlot): (1, Int64(interfaceSlot), methodSlot)
        case let .itableDynamic(interfaceTypeID, methodSlot): (2, interfaceTypeID, methodSlot)
        }
        let input = WasmVirtualCallPlanInput(
            dispatchKind: kind,
            interfaceTypeID: UInt64(bitPattern: location),
            lazyTypeID: UInt64(bitPattern: lazyTypeID),
            methodSlot: UInt64(bitPattern: Int64(methodSlot)),
            argumentCount: UInt64(argumentCount)
        )
        switch binding?.call(input)?.route {
        case .vtable: return .vtable(slot: Int(location))
        case .fixedItable: return .fixedItable(interfaceSlot: Int(location), methodSlot: methodSlot)
        case .dynamicItable: return .dynamicItable(interfaceTypeID: location, methodSlot: methodSlot)
        case .lazyIsInitialized: return .lazyHelper("kk_lazy_is_initialized")
        case .lazyGetValue: return .lazyHelper("kk_lazy_get_value")
        case .invalid, nil: return nil
        }
    }
}
