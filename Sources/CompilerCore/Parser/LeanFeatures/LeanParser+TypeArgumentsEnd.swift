import Foundation

extension LeanParser {
    private static let typeArgumentsEndEntry = featureSymbol("kswiftk_lean_parser_type_arguments_end", as: TypeArgumentsEndPlan.self)

    private typealias TypeArgumentsEndPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean type-arguments end scan.
    /// Input words: `[count, startPos, tokenClass...]`; returns the absolute
    /// index just past the closing `>`, or 0 when incomplete.
    static func typeArgumentsEndScan(_ input: [UInt64]) -> Int? {
        guard let call = typeArgumentsEndEntry, input.count >= 2 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return Int(output[0])
    }
}
