package enum LeanJVMConstantPool {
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
