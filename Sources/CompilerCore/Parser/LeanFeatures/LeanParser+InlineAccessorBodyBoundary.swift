extension LeanParser {
    static func inlineAccessorBodyEnd(in tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?) -> Int {
        guard let firstToken = tokens.first else { return tokens.endIndex }
        let result = runScan(InlineAccessorBodyBoundaryInput(tokens: tokens.map { token in
            switch token.kind {
            case .softKeyword(.get): 1
            case .softKeyword(.set): 2
            case .symbol(.lParen): 5
            case .symbol(.rParen): 6
            case .symbol(.assign): 7
            case .symbol(.lBrace): 8
            case .symbol(.rBrace): 9
            case .symbol(.lBracket): 10
            case .symbol(.rBracket): 11
            case .symbol(.colon): 21
            case .symbol(.lessThan): 22
            case .symbol(.greaterThan): 23
            case .symbol(.dot), .symbol(.questionDot), .symbol(.doubleColon): 24
            default: 0
            }
        }))
        guard let result else {
            reportUnavailable(diagnostics, at: firstToken.range)
            return tokens.endIndex
        }
        return result.position == 0 ? tokens.endIndex : tokens.startIndex + Int(result.position) - 1
    }
}
