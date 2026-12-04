import Foundation

public enum LeanClosureCapturePlanner {
    public struct Decision: Equatable, Sendable {
        public let slotCount: Int64
        public let fieldOffset: Int64
        public let isValid: Bool
    }

    public static func decision(captureCount: Int, captureIndex: Int) -> Decision? {
        guard let count = UInt64(exactly: captureCount), let index = UInt64(exactly: captureIndex) else { return nil }
        guard let result = LeanParser.closureCapturePlanDecision(captureCount: count, captureIndex: index),
              let slotCount = Int64(exactly: result.slotCount),
              let fieldOffset = Int64(exactly: result.fieldOffset) else { return nil }
        return Decision(slotCount: slotCount, fieldOffset: fieldOffset, isValid: result.valid)
    }

    public static func authoritativeDecision(captureCount: Int, captureIndex: Int) -> Decision {
        requireLeanResult(decision(captureCount: captureCount, captureIndex: captureIndex))
    }
}
