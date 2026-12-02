import Foundation

extension LeanParser {
    /// Operation codes this feature passes to the shared `lookahead` entry point.
    private enum CallArgumentOperation: UInt8 {
        case callArgumentList = 42
        case callArgumentsClose = 43
        case callArgumentExpressionStart = 44
        case parenthesizedLambdaFallback
    }

    private static let readSingleTokenCode: ReadToken = { state, _ in
        state.assumingMemoryBound(to: UInt32.self).pointee
    }

    enum CallArgumentListAction: UInt {
        case stop = 1, parseArgument, consumeComma, reportEmptyAndContinue, reportEmptyAndStop, reportSeparator
    }

    static func callArgumentListAction(
        _ token: Token?, parsed: Bool? = nil, advanced: Bool = false, diagnosed: Bool = false,
        diagnostics: DiagnosticEngine?
    ) -> CallArgumentListAction {
        let flags: UInt = parsed.map {
            8 | ($0 ? 1 : 0) | (advanced ? 2 : 0) | (diagnosed ? 4 : 0)
        } ?? 0
        guard let result = singleTokenLookahead(token, operation: .callArgumentList, argument: flags),
              let action = CallArgumentListAction(rawValue: result)
        else {
            reportUnavailable(diagnostics, at: token?.range)
            return .stop
        }
        return action
    }

    enum CallArgumentsCloseAction: UInt {
        case retain = 1, consumeOne, reportAtOpeningParen
    }

    static func callArgumentsCloseAction(_ token: Token?, diagnostics: DiagnosticEngine?) -> CallArgumentsCloseAction {
        guard let result = singleTokenLookahead(token, operation: .callArgumentsClose),
              let action = CallArgumentsCloseAction(rawValue: result)
        else {
            reportUnavailable(diagnostics, at: token?.range)
            return .retain
        }
        return action
    }

    enum CallArgumentExpressionStart: UInt {
        case expression = 1, lambda, parenthesizedLambda
    }

    static func callArgumentExpressionStart(
        _ first: Token?, next: Token?, diagnostics: DiagnosticEngine?
    ) -> CallArgumentExpressionStart {
        let nextCode = next.map { tokenCode($0.kind) } ?? .nonToken
        guard let result = singleTokenLookahead(first, operation: .callArgumentExpressionStart,
                                                argument: UInt(nextCode.rawValue)),
              let action = CallArgumentExpressionStart(rawValue: result)
        else {
            reportUnavailable(diagnostics, at: first?.range)
            return .expression
        }
        return action
    }

    static func parenthesizedLambdaFallback(
        _ next: Token?, start: Int, parsed: Bool, diagnostics: DiagnosticEngine?
    ) -> Int? {
        let argument = UInt(start) * 2 + (parsed ? 1 : 0)
        switch singleTokenLookahead(next, operation: .parenthesizedLambdaFallback, argument: argument) {
        case 1:
            return nil
        case let result? where result == UInt(start) + 2:
            return Int(result - 2)
        default:
            reportUnavailable(diagnostics, at: next?.range)
            return start
        }
    }

    private static func singleTokenLookahead(
        _ token: Token?, operation: CallArgumentOperation, argument: UInt = 0
    ) -> UInt? {
        guard let bindings else { return nil }
        let code = token.map { tokenCode($0.kind).rawValue } ?? TokenCode.nonToken.rawValue
        return withUnsafePointer(to: code) { state in
            bindings.lookahead(
                UnsafeMutableRawPointer(mutating: state), readSingleTokenCode, 1, 0, operation.rawValue, argument
            )
        }
    }
}
