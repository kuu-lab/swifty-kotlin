import Foundation

extension LeanParser {
    private static let continuationBoundaryEntry = featureSymbol("kswiftk_lean_parser_continuation_boundary", as: ContinuationBoundaryPlan.self)

    private typealias ContinuationBoundaryPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean continuation boundary decision.
    /// Input: `[prevCount, prevClasses..., nextFirst, nextSecond, oracle]`.
    static func continuationBoundaryDecide(_ input: [UInt64]) -> Bool? {
        guard input.count >= 4 else { return nil }
        let prevCount = Int(input[0])
        guard input.count >= 4 + prevCount else { return nil }
        guard let result = runScan(ContinuationBoundaryInput(
            prevClasses: Array(input[1 ..< 1 + prevCount]),
            nextFirst: input[1 + prevCount],
            nextSecond: input[2 + prevCount],
            oracle: input[3 + prevCount]
        )) else { return nil }
        return result.decision
    }
}
