import Foundation

extension LeanParser {
    /// Closure capture decisions run through the generated word-ABI batch
    /// dispatch: a missing word batch entry or operation key disables only
    /// this feature. Counts and indices are full-width words.
    static func closureCapturePlanDecision(captureCount: UInt64, captureIndex: UInt64) -> ClosureCapturePlanResult? {
        runWordBatch([ClosureCapturePlanInput(captureCount: captureCount, captureIndex: captureIndex)])?.first
    }
}
