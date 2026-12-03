import Foundation

extension LeanParser {
    /// Closure capture decisions run through the generated word-ABI batch
    /// dispatch: a missing word batch entry or operation key disables only
    /// this feature.
    static func closureCapturePlanDecision(captureCount: UInt16, captureIndex: UInt16) -> UInt64? {
        runWordBatch([ClosureCapturePlanInput(captureCount: captureCount, captureIndex: captureIndex)])?.first?.encoded
    }
}
