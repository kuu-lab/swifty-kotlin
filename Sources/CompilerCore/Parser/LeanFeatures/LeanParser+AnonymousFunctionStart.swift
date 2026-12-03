import Foundation

extension LeanParser {
    private static let anonymousFunctionStartEntry = featureSymbol(
        "kswiftk_lean_parser_anonymous_function_start", as: AnonymousFunctionStartPlan.self
    )

    private typealias AnonymousFunctionStartPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs Lean anonymous-function literal start lookahead.
    /// Input is `[count, tokenWord...]`; result is 1 for accepted and 0 for rejected.
    static func anonymousFunctionStart(_ input: [UInt64]) -> Bool? {
        guard let entry = anonymousFunctionStartEntry, !input.isEmpty else { return nil }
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
