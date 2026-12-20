import Foundation

public enum LeanBroadcastChannelPropertyGetterDispatchPlanner {
    public enum OwnerKind: UInt64 {
        case other = 0
        case interface = 1
    }

    public enum PropertyKind: UInt64 {
        case other = 0
        case property = 1
    }

    public enum CalleeKind: UInt64 {
        case other = 0
        case property = 1
        case getterAccessor = 2
        case setterAccessor = 3
    }

    public struct Plan: Equatable {
        public let getterSymbol: SymbolID
        public let interfaceTypeID: Int64
        public let methodSlot: Int
    }

    public static func plan(
        receiverSymbol: SymbolID?,
        broadcastChannelSymbol: SymbolID?,
        ownerKind: OwnerKind,
        propertyKind: PropertyKind,
        calleeKind: CalleeKind,
        propertyHasRuntimeChannelBridge: Bool,
        accessorHasRuntimeChannelBridge: Bool,
        getterSlot: Int?,
        extensionGetterSymbol: SymbolID?,
        syntheticGetterSymbol: SymbolID,
        interfaceTypeID: Int64
    ) -> Plan? {
        let leanOwnerKind: LeanBindings.BroadcastChannelPropertyGetterDispatch.OwnerKind = switch ownerKind {
        case .other: .other
        case .interface: .interface
        }
        let leanPropertyKind: LeanBindings.BroadcastChannelPropertyGetterDispatch.PropertyKind = switch propertyKind {
        case .other: .other
        case .property: .property
        }
        let leanCalleeKind: LeanBindings.BroadcastChannelPropertyGetterDispatch.CalleeKind = switch calleeKind {
        case .other: .other
        case .property: .property
        case .getterAccessor: .getterAccessor
        case .setterAccessor: .setterAccessor
        }
        let input = BroadcastChannelPropertyGetterDispatchInput(
            receiverSymbol: receiverSymbol.map(encode),
            broadcastChannelSymbol: broadcastChannelSymbol.map(encode),
            ownerKind: leanOwnerKind,
            propertyKind: leanPropertyKind,
            calleeKind: leanCalleeKind,
            propertyRuntimeBridge: propertyHasRuntimeChannelBridge,
            accessorRuntimeBridge: accessorHasRuntimeChannelBridge,
            getterSlot: getterSlot.flatMap { UInt64(exactly: $0) },
            extensionGetterSymbol: extensionGetterSymbol.map(encode),
            syntheticGetterSymbol: encode(syntheticGetterSymbol),
            interfaceTypeID: UInt64(bitPattern: interfaceTypeID)
        )
        let result = requireLeanResult(LeanParser.broadcastChannelPropertyGetterDispatch(input))
        guard result.getterKind != .none else { return nil }
        guard let getterRawValue = Int32(exactly: Int64(bitPattern: result.getterSymbol)),
              getterRawValue != SymbolID.invalid.rawValue,
              let methodSlot = Int(exactly: result.methodSlot),
              methodSlot >= 0
        else {
            preconditionFailure("LeanBroadcastChannelPropertyGetterDispatchPlanner received an invalid selection")
        }
        return Plan(
            getterSymbol: SymbolID(rawValue: getterRawValue),
            interfaceTypeID: Int64(bitPattern: result.interfaceTypeID),
            methodSlot: methodSlot
        )
    }

    private static func encode(_ symbol: SymbolID) -> UInt64 {
        UInt64(bitPattern: Int64(symbol.rawValue))
    }
}
