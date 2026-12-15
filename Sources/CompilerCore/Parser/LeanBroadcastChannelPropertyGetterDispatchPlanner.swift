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
        let input = BroadcastChannelPropertyGetterDispatchInput(
            receiverSymbol: encode(receiverSymbol),
            broadcastChannelSymbol: encode(broadcastChannelSymbol),
            ownerKind: ownerKind.rawValue,
            propertyKind: propertyKind.rawValue,
            calleeKind: calleeKind.rawValue,
            propertyRuntimeBridge: propertyHasRuntimeChannelBridge ? 1 : 0,
            accessorRuntimeBridge: accessorHasRuntimeChannelBridge ? 1 : 0,
            getterSlot: getterSlot.flatMap { UInt64(exactly: $0) } ?? .max,
            hasExtensionGetter: extensionGetterSymbol == nil ? 0 : 1,
            extensionGetterSymbol: encode(extensionGetterSymbol),
            syntheticGetterSymbol: encode(syntheticGetterSymbol),
            interfaceTypeID: UInt64(bitPattern: interfaceTypeID)
        )
        let result = requireLeanResult(LeanParser.broadcastChannelPropertyGetterDispatch(input))
        guard result.getterKind != 0 else { return nil }
        guard result.getterKind == 1 || result.getterKind == 2,
              let getterRawValue = Int32(exactly: Int64(bitPattern: result.getterSymbol)),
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

    private static func encode(_ symbol: SymbolID?) -> UInt64 {
        guard let symbol else { return .max }
        return UInt64(bitPattern: Int64(symbol.rawValue))
    }
}
