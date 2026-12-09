import Foundation

extension LeanParser {
    enum PostfixSuffixAction: UInt64 {
        case nullableReference = 1
        case typeArguments
        case call
        case trailingLambda
        case indexedAccess
        case incrementDecrement
        case nullAssert
        case callableReference
        case memberAccess
        case safeMemberAccess
        case labeledTrailingLambda
        case stop
    }

    struct PostfixSuffixDispatch {
        let action: PostfixSuffixAction
        let isSuffixStart: Bool
    }

    /// Runs the Lean postfix-loop token dispatch for up to three lookahead
    /// tokens. Missing lookahead is encoded as `nonToken` by the caller-side
    /// feature encoding before crossing the FFI boundary.
    static func postfixSuffixDispatch(
        current: TokenKind?,
        next: TokenKind?,
        third: TokenKind?,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> PostfixSuffixDispatch {
        guard let result = runWordBatch([PostfixDispatchInput(
            current: postfixDispatchWord(current),
            next: postfixDispatchWord(next),
            third: postfixDispatchWord(third)
        )])?.first,
              let action = PostfixSuffixAction(rawValue: result.action),
              result.suffixStart <= 1
        else {
            reportUnavailable(diagnostics, at: range)
            return PostfixSuffixDispatch(action: .stop, isSuffixStart: false)
        }
        return PostfixSuffixDispatch(action: action, isSuffixStart: result.suffixStart == 1)
    }

    static func postfixSuffixAction(
        current: TokenKind?,
        next: TokenKind?,
        third: TokenKind?,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> PostfixSuffixAction {
        postfixSuffixDispatch(
            current: current,
            next: next,
            third: third,
            diagnostics: diagnostics,
            range: range
        ).action
    }

    static func postfixSuffixStart(_ kind: TokenKind) -> Bool {
        postfixSuffixDispatch(
            current: kind,
            next: nil,
            third: nil,
            diagnostics: nil,
            range: nil
        ).isSuffixStart
    }

    private static func postfixDispatchWord(_ kind: TokenKind?) -> UInt64 {
        guard let kind else { return UInt64(TokenCode.nonToken.rawValue) }
        switch kind {
        case .symbol(.plusPlus): return 2001
        case .symbol(.minusMinus): return 2002
        default:
            var word = UInt64(tokenCode(kind).rawValue)
            if kind.isLabelName { word += 1024 }
            return word
        }
    }
}
