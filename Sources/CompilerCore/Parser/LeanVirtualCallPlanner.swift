import Foundation

public enum LeanVirtualCallPlanner {
    public enum Dispatch: Equatable {
        case vtable(slot: Int)
        case itable(interfaceSlot: Int, methodSlot: Int)
        case itableDynamic(interfaceType: Int64, methodSlot: Int)

        var encoded: (kind: UInt64, slot0: UInt64, slot1: UInt64)? {
            switch self {
            case let .vtable(slot):
                guard let slot = UInt64(exactly: slot) else { return nil }
                return (0, slot, 0)
            case let .itable(interfaceSlot, methodSlot):
                guard let interfaceSlot = UInt64(exactly: interfaceSlot),
                      let methodSlot = UInt64(exactly: methodSlot)
                else { return nil }
                return (1, interfaceSlot, methodSlot)
            case let .itableDynamic(interfaceType, methodSlot):
                let interfaceTypeBits = UInt64(bitPattern: interfaceType)
                guard let methodSlot = UInt64(exactly: methodSlot)
                else { return nil }
                return (2, interfaceTypeBits, methodSlot)
            }
        }
    }

    public struct Plan {
        public let dispatch: Dispatch
        public let argumentPositions: [Int]
        public let thrownChannelPosition: Int?
    }

    private static func decodedDispatch(kind: UInt64, slot0: UInt64, slot1: UInt64) -> Dispatch? {
        switch kind {
        case 0:
            guard let slot = Int(exactly: slot0) else { return nil }
            return .vtable(slot: slot)
        case 1:
            guard let interfaceSlot = Int(exactly: slot0),
                  let methodSlot = Int(exactly: slot1)
            else { return nil }
            return .itable(interfaceSlot: interfaceSlot, methodSlot: methodSlot)
        case 2:
            guard let methodSlot = Int(exactly: slot1) else { return nil }
            return .itableDynamic(interfaceType: Int64(bitPattern: slot0), methodSlot: methodSlot)
        default:
            return nil
        }
    }

    public static func plan(argumentCount: Int, dispatch: Dispatch, appendThrownChannel: Bool) -> Plan? {
        guard argumentCount >= 0, let encoded = dispatch.encoded else { return nil }
        let input: [UInt64] = [UInt64(argumentCount), encoded.kind, encoded.slot0, encoded.slot1, appendThrownChannel ? 1 : 0]
        guard let output = LeanParser.virtualCallPlan(input, argumentCount: argumentCount),
              output.count == 5 + argumentCount,
              output[0] == UInt64(argumentCount),
              let decodedDispatch = decodedDispatch(kind: output[1], slot0: output[2], slot1: output[3])
        else { return nil }
        let thrownChannelPosition: Int?
        if output[4] == 0 {
            thrownChannelPosition = nil
        } else {
            guard let encodedPosition = Int(exactly: output[4]), encodedPosition > 0 else { return nil }
            thrownChannelPosition = encodedPosition - 1
        }
        var positions: [Int] = []
        positions.reserveCapacity(argumentCount)
        for word in output.dropFirst(5) {
            guard let position = Int(exactly: word) else { return nil }
            positions.append(position)
        }
        guard positions == Array(0 ..< argumentCount) else { return nil }
        return Plan(
            dispatch: decodedDispatch,
            argumentPositions: positions,
            thrownChannelPosition: thrownChannelPosition
        )
    }
}
