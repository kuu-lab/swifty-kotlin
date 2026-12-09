import Foundation

struct ExplicitTypeArgsScanOutcome {
    let consumed: Int
    let typePositions: [Int]
}

extension LeanParser {
    static func explicitTypeArgsScan(_ input: [UInt64]) -> ExplicitTypeArgsScanOutcome?? {
        guard input.count >= 1 else { return nil }
        let count = Int(input[0])
        guard input.count >= 1 + 2 * count else { return nil }
        let tokens = Array(input[1 ..< 1 + 2 * count])
        guard let result = runScan(
            ExplicitTypeArgsScanInput(tokens: tokens),
            capacityBoost: count + 3
        ) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some(ExplicitTypeArgsScanOutcome(
            consumed: Int(result.consumed),
            typePositions: result.positions.map { Int($0) }
        ))
    }
}
