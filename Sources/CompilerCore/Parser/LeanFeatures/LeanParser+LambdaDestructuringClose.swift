import Foundation

extension LeanParser {
    private typealias LambdaDestructuringCloseEntry = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let lambdaDestructuringCloseEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_destructuring_close", as: LambdaDestructuringCloseEntry.self
    )

    /// Returns the zero-based outer closing delimiter for a `()` or `[]`
    /// destructuring parameter, or nil when it is absent or unclosed.
    static func lambdaDestructuringCloseIndex(
        in tokens: [Token],
        diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard let entry = lambdaDestructuringCloseEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        var input = [UInt64(tokens.count)]
        input.reserveCapacity(tokens.count + 1)
        for token in tokens {
            input.append(UInt64(tokenCode(token.kind).rawValue))
        }
        var output: UInt64 = 0
        let written = input.withUnsafeBufferPointer { inputBuffer in
            withUnsafeMutablePointer(to: &output) { outputPointer in
                entry(inputBuffer.baseAddress, input.count, outputPointer, 1)
            }
        }
        guard written == 1 else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        guard output > 0 else { return nil }
        guard let index = Int(exactly: output - 1), tokens.indices.contains(index) else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return index
    }
}
