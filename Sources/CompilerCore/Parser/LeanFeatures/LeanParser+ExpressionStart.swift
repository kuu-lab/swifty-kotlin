import Foundation

extension LeanParser {
    private typealias CanStartExpressionCall = @convention(c) (UInt8) -> UInt8

    private static let canStartExpressionEntry = featureSymbol(
        "kswiftk_lean_parser_can_start_expression", as: CanStartExpressionCall.self
    )

    private static func expressionStartInputCode(_ kind: TokenKind) -> UInt8 {
        switch kind {
        case .identifier, .backtickedIdentifier: return 1
        case .intLiteral: return 2
        case .longLiteral: return 3
        case .uintLiteral: return 4
        case .ulongLiteral: return 5
        case .floatLiteral: return 6
        case .doubleLiteral: return 7
        case .charLiteral: return 8
        case .stringQuote: return 9
        case .rawStringQuote: return 10
        case .multiDollarStringQuote: return 11
        case .multiDollarRawStringQuote: return 12
        case .keyword(.true): return 13
        case .keyword(.false): return 14
        case .keyword(.null): return 15
        case .keyword(.if): return 16
        case .keyword(.when): return 17
        case .keyword(.try): return 18
        case .keyword(.throw): return 19
        case .keyword(.return): return 20
        case .keyword(.for): return 21
        case .keyword(.while): return 22
        case .keyword(.do): return 23
        case .keyword(.super): return 24
        case .keyword(.this): return 25
        case .keyword(.object): return 26
        case let .keyword(keyword):
            return KotlinParser.isDeclarationModifierKeyword(keyword) ? 27 : 0
        case .softKeyword: return 28
        case .symbol(.lParen): return 29
        case .symbol(.lBrace): return 30
        case .symbol(.lBracket): return 31
        case .symbol(.minus): return 32
        case .symbol(.plus): return 33
        case .symbol(.bang): return 34
        case .symbol(.doubleColon): return 35
        case .eof: return 36
        default: return 0
        }
    }

    static func canStartExpression(_ token: Token, diagnostics: DiagnosticEngine?) -> Bool {
        guard let entry = canStartExpressionEntry else {
            reportUnavailable(diagnostics, at: token.range)
            return false
        }
        return entry(expressionStartInputCode(token.kind)) == 1
    }
}
