import Foundation

extension LeanParser {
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
        let words = tokenKinds.map(unclosedStatementDelimiterWord)
        guard let result = runScan(UnclosedStatementDelimiterInput(words: words)) else { return nil }
        guard result.unclosed <= 1 else { return nil }
        return result.unclosed == 1
    }
}
