import Foundation

extension LeanParser {
    private static let trailingLambdaAcceptanceEntry = featureSymbol(
        "kswiftk_lean_parser_trailing_lambda_acceptance", as: TrailingLambdaAcceptancePlan.self
    )

    private typealias TrailingLambdaAcceptancePlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    /// Runs the Lean trailing-lambda acceptance scan.
    /// Input words: `[count, word(0), ..., word(count-1)]`.
    static func trailingLambdaAcceptance(_ input: [UInt64]) -> Bool? {
        guard let trailingLambdaAcceptanceCall = trailingLambdaAcceptanceEntry, !input.isEmpty else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                trailingLambdaAcceptanceCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 1, output[0] <= 1 else { return nil }
        return output[0] == 1
    }
}
