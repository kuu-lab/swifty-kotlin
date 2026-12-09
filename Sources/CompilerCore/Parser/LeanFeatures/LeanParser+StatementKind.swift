import Foundation

extension LeanParser {
    static func statementKind(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 2 else { return nil }
        guard let result = runScan(StatementKindInput(
            children: Array(input.dropFirst(2)),
            leadClass: input[0]
        )) else { return nil }
        guard result.encoded <= 4 else { return nil }
        return result.encoded
    }
}
