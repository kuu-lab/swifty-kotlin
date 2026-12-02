package enum LeanJVMConstantPool {
    package enum Placement {
        case reuse(UInt16)
        case insert(UInt16, reservesSlot: Bool)
        case full
    }

    package static func place(occupied: UInt16, existing: UInt16?, tag: UInt8) -> Placement? {
        guard let encoded = LeanParser.placeJVMConstant(occupied: occupied, existing: existing ?? 0, tag: tag) else {
            return nil
        }
        if encoded == 0 { return .full }
        let index = UInt16(truncatingIfNeeded: encoded)
        switch encoded >> 16 {
        case 0: return .reuse(index)
        case 1: return .insert(index, reservesSlot: false)
        case 2: return .insert(index, reservesSlot: true)
        default: return nil
        }
    }
}
