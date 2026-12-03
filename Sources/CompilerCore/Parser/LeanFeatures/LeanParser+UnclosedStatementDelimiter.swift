import Foundation

extension LeanParser {
    private static let unclosedStatementDelimiterEntry = featureSymbol(
        "kswiftk_lean_parser_unclosed_statement_delimiter", as: UnclosedStatementDelimiterPlan.self
    )

    private typealias UnclosedStatementDelimiterPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static func unclosedStatementDelimiterWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1
        case .symbol(.rParen): return 2
        case .symbol(.lBracket): return 4
        case .symbol(.rBracket): return 8
        case .symbol(.lBrace): return 16
        case .symbol(.rBrace): return 32
        case .templateExprStart: return 64
        case .templateExprEnd: return 128
        case .symbol(.lessThan): return 256
        case .symbol(.greaterThan): return 512
        default: return 0
        }
    }

    static func unclosedStatementDelimiter(tokenKinds: some Sequence<TokenKind>) -> Bool? {
        guard let scanCall = unclosedStatementDelimiterEntry else { return nil }
        var input = tokenKinds.map(unclosedStatementDelimiterWord)
        input.insert(UInt64(input.count), at: 0)
        var output = [UInt64.max]
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                scanCall(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == 1, output[0] <= 1 else { return nil }
        return output[0] == 1
    }
}
