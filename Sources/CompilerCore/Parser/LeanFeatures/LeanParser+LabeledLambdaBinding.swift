import Foundation

extension LeanParser {
    static func labeledLambdaBindsToPostfixExpression(
        tokens: [Token],
        diagnostics: DiagnosticEngine?
    ) -> Bool {
        var input = [UInt64(tokens.count)]
        input.reserveCapacity(tokens.count + 1)
        for token in tokens {
            var word = UInt64(tokenCode(token.kind).rawValue)
            if token.kind == .symbol(.plusPlus) { word = 1001 }
            if token.kind == .symbol(.minusMinus) { word = 1002 }
            input.append(word)
        }
        guard let result = runScan(LabeledLambdaBindingInput(words: input)), result.valid != 0 else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return false
        }
        return result.binds != 0
    }
}
