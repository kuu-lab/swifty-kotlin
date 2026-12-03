import Foundation

extension LeanParser {
    /// Returns the zero-based outer closing delimiter for a `()` or `[]`
    /// destructuring parameter, or nil when it is absent or unclosed.
    static func lambdaDestructuringCloseIndex(
        in tokens: [Token],
        diagnostics: DiagnosticEngine?
    ) -> Int? {
        var words = [UInt64(tokens.count)]
        words.reserveCapacity(tokens.count + 1)
        for token in tokens {
            words.append(UInt64(tokenCode(token.kind).rawValue))
        }
        guard let result = runScan(LambdaDestructuringCloseInput(words: words)),
              let output = result.output.first else {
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
