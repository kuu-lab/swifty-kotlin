import Foundation

struct ContextParamsScanOutcome {
    let commas: [Int]
    let closeIndex: Int
}

extension LeanParser {
    /// Runs the Lean context params scan.
    /// Input: `[count, tokenClasses...]`; returns comma positions + close
    /// index, or nil when the scan fails or is unavailable.
    static func contextParamsScan(_ input: [UInt64]) -> ContextParamsScanOutcome?? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(
            ContextParamsScanInput(tokens: Array(input.dropFirst())),
            capacityBoost: input.count + 4
        ), !result.output.isEmpty else { return nil }
        let output = result.output
        if output[0] == 0 { return .some(nil) }
        guard output.count >= 2 else { return nil }
        let commaCount = Int(output[1])
        guard output.count == 3 + commaCount else { return nil }
        let commas = (0 ..< commaCount).map { Int(output[2 + $0]) }
        return .some(ContextParamsScanOutcome(commas: commas, closeIndex: Int(output[2 + commaCount])))
    }
}
