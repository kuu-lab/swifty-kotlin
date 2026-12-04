import Foundation

extension LeanParser {
    private static let klibLambdaCapturesEntry = featureSymbol(
        "kswiftk_lean_parser_klib_lambda_captures", as: WordPlan.self
    )

    /// Runs the Lean imported-lambda capture calculation. The input and output
    /// word layouts are documented in `KlibLambdaCapturesFFI.lean`.
    static func klibLambdaCaptures(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard let entry = klibLambdaCapturesEntry, input.count >= 6, outputCapacity >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        var result: [Int] = []
        result.reserveCapacity(Int(count))
        for word in output[0..<Int(count)] {
            guard let value = Int(exactly: word) else { return nil }
            result.append(value)
        }
        return result
    }
}
