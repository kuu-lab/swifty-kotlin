import Foundation

extension LeanParser {
    static func mavenRequestSelection(_ input: [UInt64]) -> Int? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(
            MavenRequestsInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.position <= UInt64(Int.max) else { return nil }
        return Int(result.position)
    }
}
