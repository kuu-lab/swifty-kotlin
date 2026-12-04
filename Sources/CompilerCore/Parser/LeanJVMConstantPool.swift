import Foundation

package enum LeanJVMConstantPool {
    package enum EntryKind: UInt8 {
        case int = 1
        case float = 2
        case long = 3
        case double = 4
        case boolean = 5
        case string = 6
    }

    package static func encode(_ kind: EntryKind, bits: UInt64) -> Data? {
        let input = JVMConstantEntryInput(kind: kind.rawValue, bits: bits)
        guard let result = try? LeanParser.wordTransport?.call(input),
              (1 ... MemoryLayout<UInt64>.size).contains(Int(result.payloadSize))
        else { return nil }
        var bytes = Data([result.tag])
        withUnsafeBytes(of: result.payload.littleEndian) { payload in
            bytes.append(contentsOf: payload.prefix(Int(result.payloadSize)))
        }
        return bytes
    }

    package enum Placement {
        case reuse(UInt16)
        case insert(UInt16, reservesSlot: Bool)
        case full
    }

    package static func place(occupied: UInt16, existing: UInt16?, tag: UInt8) -> Placement? {
        let input = PoolPlacementInput(occupied: occupied, existing: existing ?? 0, tag: tag)
        guard let result = LeanParser.bindings?.scalars.poolPlacement.call(input) else { return nil }
        switch result.slots {
        case 0: return result.index == 0 ? .full : .reuse(result.index)
        case 1: return .insert(result.index, reservesSlot: false)
        case 2: return .insert(result.index, reservesSlot: true)
        default: return nil
        }
    }
}
