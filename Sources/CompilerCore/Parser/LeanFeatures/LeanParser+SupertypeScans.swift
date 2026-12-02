import Foundation

extension LeanParser {
    /// Operation codes this feature passes to the shared `lookahead` entry point.
    private enum SupertypeOperation: UInt8 {
        case supertypeEntry = 52
        case delegateExpressionSpan = 38
        case supertypeConstructorTail = 39
        case supertypeConstructorArgument = 40
        case braceBody = 46
        case topLevelSemicolonSpan = 47
    }

    private static let scanBracketLiteralEntry = featureSymbol("kswiftk_lean_parser_scan_bracket_literal", as: ScanBracketLiteral.self)
    private static let stepDelegateBracesEntry = featureSymbol("kswiftk_lean_parser_step_delegate_braces", as: StepDelegateBraces.self)

    private typealias ParseBracketElement = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias ScanBracketLiteral = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, ParseBracketElement, Int, Int
    ) -> UInt64

    private typealias StepDelegateBraces = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> Int32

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

    private static let readSupertypeToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return delegateTokenCode(tokens[index].kind).rawValue
    }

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

    static func scanSupertypeEntry(
        _ tokens: [Token], from start: Int, diagnostics: DiagnosticEngine?
    ) -> (end: Int, hasSeparator: Bool, byIndex: Int?)? {
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens[start...].first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readSupertypeToken,
                    buffer.count, start, SupertypeOperation.supertypeEntry.rawValue, 0
                )
            }
        }
        guard result > 0, result != UInt.max else {
            reportUnavailable(diagnostics, at: tokens[start...].first?.range)
            return nil
        }
        let packed = result - 1
        // The low 32 bits hold the length and separator flag. The high bits hold a one-based by offset.
        let boundary = UInt32(truncatingIfNeeded: packed)
        let length = Int(boundary >> 1)
        let hasSeparator = boundary & 1 != 0
        let byOffset = Int(packed >> 32)
        guard length <= tokens.count - start, !hasSeparator || length < tokens.count - start,
              byOffset <= length
        else {
            reportUnavailable(diagnostics, at: tokens[start...].first?.range)
            return nil
        }
        return (start + length, hasSeparator, byOffset == 0 ? nil : start + byOffset - 1)
    }

    static func filterDelegateExpressionSemicolons(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Token] {
        filterSemicolonSpans(tokens, operation: .delegateExpressionSpan, diagnostics: diagnostics)
    }

    static func filterTopLevelSemicolons(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Token] {
        filterSemicolonSpans(tokens, operation: .topLevelSemicolonSpan, diagnostics: diagnostics)
    }

    private static func filterSemicolonSpans(
        _ tokens: ArraySlice<Token>, operation: SupertypeOperation, diagnostics: DiagnosticEngine?
    ) -> [Token] {
        guard !tokens.isEmpty else { return [] }
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return []
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                var retained: [Token] = []
                retained.reserveCapacity(buffer.count)
                var offset = 0
                while offset < buffer.count {
                    let result = bindings.lookahead(
                        UnsafeMutableRawPointer(mutating: state), readSupertypeToken,
                        buffer.count, offset, operation.rawValue, 0
                    )
                    guard result > 0, let end = Int(exactly: result - 1),
                          end >= offset, end <= buffer.count,
                          end == buffer.count || buffer[end].kind == .symbol(.semicolon)
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return []
                    }
                    retained.append(contentsOf: buffer[offset..<end])
                    if end == buffer.count { break }
                    offset = end + 1
                }
                return retained
            }
        }
    }

    enum SupertypeConstructorTail: Equatable {
        case typeOnly
        case call(arguments: Range<Int>)
    }

    static func scanSupertypeConstructorTail(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> SupertypeConstructorTail? {
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readSupertypeToken,
                    buffer.count, 0, SupertypeOperation.supertypeConstructorTail.rawValue, 0
                )
            }
        }
        switch result {
        case 0: return nil
        case 1: return .typeOnly
        default:
            guard let close = Int(exactly: result - 2), close > 0, close < tokens.count else {
                reportUnavailable(diagnostics, at: tokens.first?.range)
                return nil
            }
            return .call(arguments: (tokens.startIndex + 1)..<(tokens.startIndex + close))
        }
    }

    static func supertypeConstructorArgumentRanges(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Range<Int>] {
        guard !tokens.isEmpty else { return [] }
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return []
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                var ranges: [Range<Int>] = []
                var offset = 0
                while offset < buffer.count {
                    let result = bindings.lookahead(
                        UnsafeMutableRawPointer(mutating: state), readSupertypeToken,
                        buffer.count, offset, SupertypeOperation.supertypeConstructorArgument.rawValue, 0
                    )
                    guard result > 0, let end = Int(exactly: result - 1),
                          end >= offset, end <= buffer.count
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return []
                    }
                    ranges.append((tokens.startIndex + offset)..<(tokens.startIndex + end))
                    if end == buffer.count { break }
                    offset = end + 1
                }
                return ranges
            }
        }
    }

    static func scanBraceBody(
        _ tokens: ArraySlice<Token>, rewindIfUnclosed: Bool, diagnostics: DiagnosticEngine?
    ) -> (bodyEnd: Int, cursor: Int, balanced: Bool)? {
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readSupertypeToken,
                    buffer.count, 0, SupertypeOperation.braceBody.rawValue, rewindIfUnclosed ? 1 : 0
                )
            }
        }
        guard result > 0, result != UInt.max else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let packed = result - 1
        let offset = Int(packed >> 2)
        let action = packed & 3
        guard offset > 0, offset <= tokens.count, action <= 2, action != 1 || offset < tokens.count else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let bodyEnd = tokens.startIndex + offset
        let cursor = action == 2 ? tokens.startIndex : bodyEnd + (action == 1 ? 1 : 0)
        return (bodyEnd, cursor, action == 1)
    }

    private static func delegateTokenCode(_ kind: TokenKind) -> TokenCode {
        kind == .keyword(.try) ? .tryKeyword : controlFlowTokenCode(kind)
    }

    struct DelegateExpressionBraceTracker {
        private let diagnostics: DiagnosticEngine?
        // Lean returns the tracker state in the low nibble and the stack edit in the high nibble.
        private var state: UInt8 = 0
        private var previous = TokenCode.other
        private var markers: [Bool] = []

        init(diagnostics: DiagnosticEngine?) {
            self.diagnostics = diagnostics
        }

        mutating func note(_ kind: TokenKind, atTopLevel: Bool) {
            guard state != 0 || (atTopLevel && kind == .softKeyword(.by)) else { return }
            let current = delegateTokenCode(kind)
            let options: UInt8 = (atTopLevel ? 1 : 0) | (markers.last == true ? 2 : 0)
            guard let result = stepDelegateBracesEntry?(
                state, UInt8(previous.rawValue), UInt8(current.rawValue), options
            ), let next = UInt8(exactly: result) else {
                reportUnavailable(diagnostics, at: nil)
                return
            }
            switch next >> 4 {
            case 1: _ = markers.popLast()
            case 2: markers.append(false)
            case 3: markers.append(true)
            default: break
            }
            state = next & 15
            previous = current
        }

        var commaEndsSupertypeEntry: Bool { state & 2 == 0 }

        func braceContinuesDelegateExpression() -> Bool { state & 8 != 0 }
    }
}
