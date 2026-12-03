import Foundation

public enum LeanClosureCapturePlanner {
    public struct Decision: Equatable, Sendable {
        public let slotCount: Int64
        public let fieldOffset: Int64
        public let isValid: Bool
    }

    public static func decision(captureCount: Int, captureIndex: Int) -> Decision? {
        guard let count = UInt64(exactly: captureCount), let index = UInt64(exactly: captureIndex) else { return nil }
        return LeanParser.closureCaptureDecision(count: count, index: index)
    }

    public static func authoritativeDecision(captureCount: Int, captureIndex: Int) -> Decision {
        requireLeanResult(decision(captureCount: captureCount, captureIndex: captureIndex))
    }
}
