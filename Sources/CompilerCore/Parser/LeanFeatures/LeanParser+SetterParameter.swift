extension LeanParser {
    private enum SetterParameterToken: UInt64 {
        case other = 0
        case openParen = 1
        case closeParen = 2
        case openBracket = 3
        case closeBracket = 4
        case colon = 5
        case name = 6

        init(_ kind: TokenKind) {
            switch kind {
            case .symbol(.lParen): self = .openParen
            case .symbol(.rParen): self = .closeParen
            case .symbol(.lBracket): self = .openBracket
            case .symbol(.rBracket): self = .closeBracket
            case .symbol(.colon): self = .colon
            default:
                self = kind.isLabelName && TypeRefParserCore.isDeclarationNameToken(kind) ? .name : .other
            }
        }
    }

    static func setterParameterScan(_ tokens: [Token]) -> SetterParameterResult? {
        let input = SetterParameterScanInput(tokens: tokens.map { SetterParameterToken($0.kind).rawValue })
        guard let result = runScan(input),
              result.name <= UInt64(tokens.count),
              result.missingType <= UInt64(tokens.count),
              result.modifierPrefix.allSatisfy({ $0 > 0 && $0 <= UInt64(tokens.count) })
        else {
            return nil
        }
        return result
    }
}
