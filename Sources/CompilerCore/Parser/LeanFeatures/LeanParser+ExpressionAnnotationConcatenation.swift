extension LeanParser {
    static func expressionAnnotationConcatenatedArguments(_ tokens: ArraySlice<Token>) -> Set<Int> {
        let kinds = tokens.map { expressionAnnotationTokenTag($0.kind) }
        let scan = requireLeanResult(runScan(
            ExpressionAnnotationConcatenationInput(tokens: kinds),
            capacityBoost: kinds.count
        ))
        return Set(scan.argumentIndices.map(Int.init))
    }

    private static func expressionAnnotationTokenTag(_ kind: TokenKind) -> UInt8 {
        switch kind {
        case .symbol(.lParen): 1
        case .symbol(.rParen): 2
        case .symbol(.lBracket): 3
        case .symbol(.rBracket): 4
        case .symbol(.lBrace): 5
        case .symbol(.rBrace): 6
        case .symbol(.comma): 7
        case .symbol(.plus): 8
        default: 0
        }
    }
}
