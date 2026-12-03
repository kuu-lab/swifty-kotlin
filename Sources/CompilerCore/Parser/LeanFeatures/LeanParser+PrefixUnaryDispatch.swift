import Foundation

extension LeanParser {
    private static let prefixUnaryDispatchEntry = featureSymbol(
        "kswiftk_lean_parser_prefix_unary_dispatch", as: PrefixUnaryDispatchPlan.self
    )

    private typealias PrefixUnaryDispatchPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs Lean prefix-unary dispatch. Input is `[2, currentWord, nextWord]`;
    /// the output action is defined by `ParserProofs.PrefixUnaryDispatch`.
    static func prefixUnaryDispatch(_ input: [UInt64]) -> UInt64? {
        guard let entry = prefixUnaryDispatchEntry, input.count == 3 else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1, output[0] != UInt64.max else { return nil }
        return output[0]
    }
}
