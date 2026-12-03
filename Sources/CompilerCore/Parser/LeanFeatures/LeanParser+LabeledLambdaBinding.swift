import Foundation

extension LeanParser {
    private typealias LabeledLambdaBindingEntry = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let labeledLambdaBindingEntry = featureSymbol(
        "kswiftk_lean_parser_labeled_lambda_binding", as: LabeledLambdaBindingEntry.self
    )

    static func labeledLambdaBindsToPostfixExpression(
        tokens: [Token],
        diagnostics: DiagnosticEngine?
    ) -> Bool {
        guard let entry = labeledLambdaBindingEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return false
        }
        var input = [UInt64(tokens.count)]
        input.reserveCapacity(tokens.count + 1)
        for token in tokens {
            var word = UInt64(tokenCode(token.kind).rawValue)
            if token.kind == .symbol(.plusPlus) { word = 1001 }
            if token.kind == .symbol(.minusMinus) { word = 1002 }
            input.append(word)
        }
        var output: UInt64 = 0
        let written = input.withUnsafeBufferPointer { inputBuffer in
            withUnsafeMutablePointer(to: &output) { outputPointer in
                entry(inputBuffer.baseAddress, input.count, outputPointer, 1)
            }
        }
        guard written == 1 else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return false
        }
        return output != 0
    }
}
