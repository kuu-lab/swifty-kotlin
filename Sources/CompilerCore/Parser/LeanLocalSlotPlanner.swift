import Foundation

public enum LeanLocalSlotPlanner {
    public enum Decision: Equatable {
        case allocated(Int)
        case rejected
    }

    public static func decide(nextSlot: Int, width: Int) -> Decision {
        if let rows = LeanParser.runWordBatch([LocalSlotAllocationInput(nextSlot: UInt64(nextSlot), width: UInt64(width))]),
           let raw = rows.first?.next {
            if raw == UInt64.max { return .rejected }
            return .allocated(Int(raw))
        }
        preconditionFailure("LeanLocalSlotPlanner did not return a valid result")
    }
}
