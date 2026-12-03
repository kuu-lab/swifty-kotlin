import Foundation

extension LeanParser {
    private static let continuationBoundaryEntry = featureSymbol("kswiftk_lean_parser_continuation_boundary", as: ContinuationBoundaryPlan.self)

    private typealias ContinuationBoundaryPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean continuation boundary decision.
    /// Input: `[prevCount, prevClasses..., nextFirst, nextSecond, oracle]`.
    static func continuationBoundaryDecide(_ input: [UInt64]) -> Bool? {
        guard let call = continuationBoundaryEntry, input.count >= 4 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return output[0] == 1
    }
}
