import Foundation

extension LeanParser {
    static func trailingLambdaAcceptance(_ input: [UInt64]) -> Bool? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(TrailingLambdaAcceptanceInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.accept <= 1 else { return nil }
        return result.accept == 1
    }
}
