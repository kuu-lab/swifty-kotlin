import Foundation

extension LeanParser {
    static func doBodyScan(_ input: [UInt64]) -> UInt64? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(DoBodyScanInput(tokens: Array(input.dropFirst()))) else { return nil }
        return result.consumed
    }
}
