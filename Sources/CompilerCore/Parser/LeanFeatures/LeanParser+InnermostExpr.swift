import Foundation

extension LeanParser {
    static func innermostExpr(_ input: [UInt64]) -> UInt64?? {
        guard input.count >= 2 else { return nil }
        let count = Int(input[0])
        guard input.count >= 2 + 3 * count else { return nil }
        let entries = Array(input[1 ..< 1 + 3 * count])
        let offset = input[1 + 3 * count]
        guard let result = runScan(InnermostExprInput(entries: entries, offset: offset)) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some(result.exprID)
    }
}
