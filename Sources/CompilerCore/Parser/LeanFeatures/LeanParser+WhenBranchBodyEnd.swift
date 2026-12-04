import Foundation

extension LeanParser {
    static func whenBranchBodyEnd(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(WhenBranchBodyEndInput(words: Array(input.dropFirst()))) else { return nil }
        return result.endOffset
    }
}
