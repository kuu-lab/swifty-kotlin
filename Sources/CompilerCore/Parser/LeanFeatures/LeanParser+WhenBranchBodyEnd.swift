import Foundation

extension LeanParser {
    private static let whenBranchBodyEndEntry = featureSymbol(
        "kswiftk_lean_parser_when_branch_body_end", as: WhenBranchBodyEndPlan.self
    )

    private typealias WhenBranchBodyEndPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean `when` branch-body end scan.
    /// Input words: `[count, word...]`; returns the zero-based end offset in
    /// the supplied token suffix.
    static func whenBranchBodyEnd(_ input: [UInt64]) -> UInt64? {
        guard let whenBranchBodyEndCall = whenBranchBodyEndEntry, !input.isEmpty else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                whenBranchBodyEndCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 1, output[0] != UInt64.max else { return nil }
        return output[0]
    }
}
