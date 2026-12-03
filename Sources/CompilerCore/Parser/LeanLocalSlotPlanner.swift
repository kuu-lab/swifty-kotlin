import Foundation

public enum LeanLocalSlotPlanner {
    public enum Decision: Equatable {
        case allocated(Int)
        case rejected
    }

    public static func decide(nextSlot: Int, width: Int) -> Decision {
        let raw = requireLeanResult(LeanParser.allocateLocalSlotRaw(nextSlot: nextSlot, width: width))
        return raw == UInt64.max ? .rejected : .allocated(Int(raw))
    }
}
