import Foundation

public enum LeanClosureCapturePlanner {
    public struct Decision: Equatable, Sendable {
        public let slotCount: Int64
        public let fieldOffset: Int64
        public let isValid: Bool
    }

    public static func decision(captureCount: Int, captureIndex: Int) -> Decision? {
        guard captureCount >= 0, captureIndex >= 0, captureCount < 65536, captureIndex < 65536 else { return nil }
        guard let encoded = LeanParser.closureCapturePlanDecision(
            captureCount: UInt16(captureCount), captureIndex: UInt16(captureIndex)
        ) else { return nil }
        return Decision(
            slotCount: Int64(encoded % 65536),
            fieldOffset: Int64((encoded / 65536) % 65536),
            isValid: encoded / 4_294_967_296 != 0
        )
    }

    public static func fallbackDecision(captureCount: Int, captureIndex: Int) -> Decision {
        Decision(
            slotCount: Int64(captureCount + 2),
            fieldOffset: Int64(captureIndex + 2),
            isValid: captureIndex < captureCount
        )
    }

    public static func authoritativeDecision(captureCount: Int, captureIndex: Int) -> Decision {
        decision(captureCount: captureCount, captureIndex: captureIndex)
            ?? fallbackDecision(captureCount: captureCount, captureIndex: captureIndex)
    }
}
