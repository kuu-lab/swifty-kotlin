import Foundation

public enum LeanLocalSlotPlanner {
    public enum Decision: Equatable {
        case allocated(Int)
        case rejected
    }

    public static func decide(nextSlot: Int, width: Int) -> Decision {
        if let raw = LeanParser.allocateLocalSlotRaw(nextSlot: nextSlot, width: width) {
            if raw == UInt64.max { return .rejected }
            return .allocated(Int(raw))
        }
        return fallback(nextSlot: nextSlot, width: width)
    }

    private static func fallback(nextSlot: Int, width: Int) -> Decision {
        guard width > 0, nextSlot + width <= 65_535 else { return .rejected }
        return .allocated(nextSlot + width)
    }
}
