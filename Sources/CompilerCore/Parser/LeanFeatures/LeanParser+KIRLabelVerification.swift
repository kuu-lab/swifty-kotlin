import Foundation

extension LeanParser {
    static func kirLabelFailureIndices(_ input: [UInt64], limit: Int, bodyCount: Int) -> [Int]? {
        guard input.count >= 2, limit > 0 else { return nil }
        guard let result = runScan(KIRLabelVerificationInput(words: input)), result.valid != 0 else { return nil }
        var indices: [Int] = []
        for rawIndex in result.failures {
            guard let index = Int(exactly: rawIndex), index > (indices.last ?? -1), index < bodyCount else {
                return nil
            }
            indices.append(index)
        }
        return indices
    }
}
