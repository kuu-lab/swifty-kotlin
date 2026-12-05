import Foundation

extension LeanParser {
    static func erasedGenericReturnLambdaClaims(words: [UInt64]) -> [UInt64]? {
        guard let result = runScan(
            ErasedGenericReturnLambdaClaimsInput(words: words),
            capacityBoost: words.count
        ), result.words.count.isMultiple(of: 3) else {
            return nil
        }
        return result.words
    }
}
