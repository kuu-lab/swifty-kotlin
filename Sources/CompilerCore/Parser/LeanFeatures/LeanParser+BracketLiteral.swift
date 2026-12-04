import Foundation

extension LeanParser {
    private static let scanBracketLiteralEntry = featureSymbol(
        "kswiftk_lean_parser_scan_bracket_literal", as: ScanBracketLiteral.self
    )

    private typealias ParseBracketElement = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias ScanBracketLiteral = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, ParseBracketElement, Int, Int
    ) -> UInt64

    private final class BracketLiteralState {
        let parser: BuildASTPhase.ExpressionParser
        var arguments: [CallArgument] = []

        init(parser: BuildASTPhase.ExpressionParser) {
            self.parser = parser
        }
    }

    private static let readBracketToken: ReadToken = { state, index in
        let literal = Unmanaged<BracketLiteralState>.fromOpaque(state).takeUnretainedValue()
        guard literal.parser.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return tokenCode(literal.parser.tokens[index].kind).rawValue
    }

    private static let parseBracketElement: ParseBracketElement = { state, index in
        let literal = Unmanaged<BracketLiteralState>.fromOpaque(state).takeUnretainedValue()
        let parser = literal.parser
        guard index >= parser.tokens.startIndex, index <= parser.tokens.endIndex else {
            return UInt64(max(index, 0)) << 1
        }
        parser.index = index
        guard let expression = parser.parseExpression(minPrecedence: 0),
              let endIndex = UInt64(exactly: parser.index), endIndex <= UInt64.max >> 1
        else {
            return UInt64(max(parser.index, 0)) << 1
        }
        literal.arguments.append(CallArgument(expr: expression))
        return (endIndex << 1) | 1
    }

    /// Scans a bracket literal by driving element parsing from Lean: the scan
    /// decides where elements start, when commas continue, and when the
    /// closing bracket accepts, while each element is parsed by the Swift
    /// expression parser through a callback.
    static func scanBracketLiteral(
        _ parser: BuildASTPhase.ExpressionParser
    ) -> (accepted: Bool, arguments: [CallArgument])? {
        guard let scanBracketLiteralCall = scanBracketLiteralEntry else {
            reportUnavailable(parser.diagnostics, at: parser.current()?.range)
            return nil
        }
        let state = BracketLiteralState(parser: parser)
        let start = parser.index
        let count = parser.tokens.endIndex
        let result = withExtendedLifetime(state) {
            scanBracketLiteralCall(
                Unmanaged.passUnretained(state).toOpaque(), readBracketToken, parseBracketElement,
                count, start
            )
        }
        guard result != UInt64.max,
              let consumed = Int(exactly: result >> 1)
        else {
            reportUnavailable(parser.diagnostics, at: parser.current()?.range)
            return nil
        }
        let (endIndex, overflow) = start.addingReportingOverflow(consumed)
        guard !overflow, endIndex >= start, endIndex <= parser.tokens.endIndex else {
            reportUnavailable(parser.diagnostics, at: parser.current()?.range)
            return nil
        }
        parser.index = endIndex
        return (result & 1 != 0, state.arguments)
    }
}
