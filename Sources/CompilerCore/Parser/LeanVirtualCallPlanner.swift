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

    public static func plan(argumentCount: Int, dispatch: Dispatch, appendThrownChannel: Bool) -> Plan? {
        guard argumentCount >= 0, let encoded = dispatch.encoded else { return nil }
        let input: [UInt64] = [UInt64(argumentCount), encoded.kind, encoded.slot0, encoded.slot1, appendThrownChannel ? 1 : 0]
        guard let output = LeanParser.virtualCallPlan(input, argumentCount: argumentCount),
              output.count == 5 + argumentCount,
              output[0] == UInt64(argumentCount),
              output[1] == encoded.kind,
              output[2] == encoded.slot0,
              output[3] == encoded.slot1,
              output[4] == (appendThrownChannel ? 1 : 0)
        else { return nil }
        var positions: [Int] = []
        positions.reserveCapacity(argumentCount)
        for word in output.dropFirst(5) {
            guard let position = Int(exactly: word) else { return nil }
            positions.append(position)
        }
        guard positions == Array(0 ..< argumentCount) else { return nil }
        return Plan(
            dispatch: dispatch,
            argumentPositions: positions,
            thrownChannelPosition: appendThrownChannel ? argumentCount : nil
        )
    }
}
