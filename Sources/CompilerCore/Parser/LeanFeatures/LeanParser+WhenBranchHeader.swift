import Foundation

extension LeanParser {
    static func whenBranchHeader(_ input: [UInt64]) -> Bool? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(WhenBranchHeaderInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.accept <= 1 else { return nil }
        return result.accept == 1
    }
}
