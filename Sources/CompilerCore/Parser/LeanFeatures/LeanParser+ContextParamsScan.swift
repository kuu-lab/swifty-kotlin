import Foundation

struct ContextParamsScanOutcome {
    let commas: [Int]
    let closeIndex: Int
}

extension LeanParser {
    private static let contextParamsScanEntry = featureSymbol("kswiftk_lean_parser_context_params_scan", as: ContextParamsScanPlan.self)

    private typealias ContextParamsScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean context params scan.
    /// Input: `[count, tokenClasses...]`; returns comma positions + close
    /// index, or nil when the scan fails or is unavailable.
    static func contextParamsScan(_ input: [UInt64]) -> ContextParamsScanOutcome?? {
        guard let call = contextParamsScanEntry, input.count >= 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: input.count + 3)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 1, count <= output.count else { return nil }
        if output[0] == 0 { return .some(nil) }
        let commaCount = Int(output[1])
        guard count == 3 + commaCount else { return nil }
        let commas = (0 ..< commaCount).map { Int(output[2 + $0]) }
        return .some(ContextParamsScanOutcome(commas: commas, closeIndex: Int(output[2 + commaCount])))
    }
}
