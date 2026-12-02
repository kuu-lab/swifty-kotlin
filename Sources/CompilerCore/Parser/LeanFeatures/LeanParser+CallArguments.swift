import Foundation

extension LeanParser {
    /// Operation codes this feature passes to the shared `lookahead` entry point.
    private enum CallArgumentOperation: UInt8 {
        case callArgumentList = 42
        case callArgumentsClose = 43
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
