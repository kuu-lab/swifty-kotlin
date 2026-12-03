import Foundation

struct NamedTypeScanOutcome {
    let success: Bool
    let consumed: Int
    let nullable: Bool
    let segments: Int
}

extension LeanParser {
    /// Runs the Lean named type boundary scan.
    /// Input words: `[count, class(0), width(0), class(1), width(1), ...]`.
    static func namedTypeScan(_ input: [UInt64]) -> NamedTypeScanOutcome? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(NamedTypeScanInput(pairs: Array(input.dropFirst()))) else { return nil }
        return NamedTypeScanOutcome(
            success: result.success != 0,
            consumed: Int(result.consumed),
            nullable: result.nullable != 0,
            segments: Int(result.segments)
        )
    }
}
