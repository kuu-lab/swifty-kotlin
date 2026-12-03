import Foundation

enum LeanPostfixDispatch: UInt8 {
    case stop = 0
    case questionCallableReference = 1
    case typeArguments = 2
    case call = 3
    case trailingLambda = 4
    case labeledTrailingLambda = 5
    case indexedAccess = 6
    case increment = 7
    case decrement = 8
    case nullAssert = 9
    case callableReference = 10
    case memberAccess = 11
    case safeMemberAccess = 12
}

extension LeanParser {
    private typealias PostfixDispatchCall = @convention(c) (UInt8, UInt8, UInt8) -> UInt8
    private typealias PostfixSuffixStartCall = @convention(c) (UInt8) -> UInt8

    private static let postfixDispatchEntry = featureSymbol(
        "kswiftk_lean_parser_postfix_dispatch", as: PostfixDispatchCall.self
    )
    private static let postfixSuffixStartEntry = featureSymbol(
        "kswiftk_lean_parser_postfix_suffix_start", as: PostfixSuffixStartCall.self
    )

    private static func postfixInputCode(_ token: Token?) -> UInt8 {
        guard let token else { return 14 }
        return postfixInputCode(token.kind)
    }

    private static func postfixInputCode(_ kind: TokenKind) -> UInt8 {
        switch kind {
        case .symbol(.lParen): return 1
        case .symbol(.lBrace): return 2
        case .symbol(.lBracket): return 3
        case .symbol(.plusPlus): return 4
        case .symbol(.minusMinus): return 5
        case .symbol(.bangBang): return 6
        case .symbol(.doubleColon): return 7
        case .symbol(.dot): return 8
        case .symbol(.questionDot): return 9
        case .symbol(.lessThan): return 10
        case .symbol(.question): return 11
        case .symbol(.at): return 13
        case .eof: return 14
        default:
            return kind.isLabelName ? 12 : 0
        }
    }

    static func postfixDispatch(
        current: Token?, next: Token?, second: Token?,
        diagnostics: DiagnosticEngine?
    ) -> LeanPostfixDispatch? {
        guard let entry = postfixDispatchEntry else {
            reportUnavailable(diagnostics, at: current?.range)
            return nil
        }
        let result = entry(postfixInputCode(current), postfixInputCode(next), postfixInputCode(second))
        guard result != UInt8.max, let dispatch = LeanPostfixDispatch(rawValue: result) else {
            reportUnavailable(diagnostics, at: current?.range)
            return nil
        }
        return dispatch
    }

    static func isPostfixSuffixStart(_ kind: TokenKind, diagnostics: DiagnosticEngine?) -> Bool {
        guard let entry = postfixSuffixStartEntry else {
            reportUnavailable(diagnostics, at: nil)
            return false
        }
        return entry(postfixInputCode(kind)) == 1
    }
}
