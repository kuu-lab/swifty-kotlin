import Foundation

extension LeanParser {
    static func runtimeVariantSelection(_ input: [UInt64]) -> (found: Bool, position: Int)? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(RuntimeVariantInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.status <= 1, result.position <= UInt64(Int.max) else { return nil }
        return (result.status == 1, Int(result.position))
    }
}
