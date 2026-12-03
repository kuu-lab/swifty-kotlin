import Foundation

extension LeanParser {
    private static let whenBranchHeaderEntry = featureSymbol(
        "kswiftk_lean_parser_when_branch_header", as: WhenBranchHeaderPlan.self
    )

    private typealias WhenBranchHeaderPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean `when` branch-header lookahead.
    /// Input is `[count, tokenWord...]`; result is 1 for accepted and 0 for rejected.
    static func whenBranchHeader(_ input: [UInt64]) -> Bool? {
        guard let entry = whenBranchHeaderEntry, !input.isEmpty else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1, output[0] <= 1 else { return nil }
        return output[0] == 1
    }
}
