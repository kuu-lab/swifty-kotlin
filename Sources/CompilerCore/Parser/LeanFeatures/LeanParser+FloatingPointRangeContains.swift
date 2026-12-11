import Foundation

extension LeanParser {
    /// Floating-point range membership plans use the generated word-ABI batch
    /// dispatch because type identities are full-width words.
    static func floatingPointRangeContainsDecision(
        _ input: FloatingPointRangeContainsInput
    ) -> FloatingPointRangeContainsResult? {
        runWordBatch([input])?.first
    }
}
