import Foundation

extension LeanParser {
    /// Operation codes this feature passes to the shared `lookahead` entry point.
    private enum FunctionTypeHeaderOperation: UInt8 {
        case functionTypePrefix = 53
        case functionTypeParens
        case functionTypeNullableSuffix
        case receiverFunctionTypeDelimiter
    }

    /// Token code the Lean function-type header scan expects for a `suspend` modifier.
    private static let suspendModifierTokenCode: UInt32 = 91

    private static let readFunctionTypeHeaderToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return switch tokens[index].kind {
        case .keyword(.suspend): suspendModifierTokenCode
        case let .softKeyword(keyword) where keyword.rawValue == "suspend": suspendModifierTokenCode
        default: tokenCode(tokens[index].kind).rawValue
        }
    }

    enum FunctionTypePrefixKind: UInt {
        case none, parenthesized, receiver, annotation
    }

    struct FunctionTypePrefixPlan: Equatable {
        let kind: FunctionTypePrefixKind
        let bodyStart: Int
        let contextParameterRange: Range<Int>?
        let isSuspend: Bool
    }

    enum FunctionTypeParenHeader: Equatable {
        case notOpen
        case unterminated
        case grouped(closeParen: Int)
        case function(closeParen: Int)
    }

    struct ReceiverFunctionTypeDelimiter: Equatable {
        let parenStart: Int
        let nullable: Bool
    }

    private static func functionTypeHeaderLookahead(
        _ tokens: [Token], from start: Int, operation: FunctionTypeHeaderOperation, diagnostics: DiagnosticEngine?
    ) -> UInt? {
        let range = tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : tokens.last?.rangeIfAvailable
        guard start >= 0, start <= tokens.count, let bindings else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readFunctionTypeHeaderToken,
                    buffer.count, start, operation.rawValue, 0
                )
            }
        }
        guard result != 0, result != UInt.max else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return result
    }

    static func functionTypePrefix(
        in tokens: [Token], from start: Int, diagnostics: DiagnosticEngine?
    ) -> FunctionTypePrefixPlan? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: start, operation: .functionTypePrefix, diagnostics: diagnostics
        ) else { return nil }
        let raw = encoded - 1
        let bodyStart = raw >> 5
        let flags = (raw >> 2) & 7
        guard let startIndex = Int(exactly: bodyStart), startIndex <= tokens.count,
              let kind = FunctionTypePrefixKind(rawValue: raw & 3)
        else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
            return nil
        }

        let hasContext = flags & 1 != 0
        let leadingSuspend = flags & 2 != 0
        let trailingSuspend = flags & 4 != 0
        let contextParameterRange: Range<Int>?
        if hasContext {
            let contextStart = start + (leadingSuspend ? 1 : 0)
            let closeParen = startIndex - (trailingSuspend ? 2 : 1)
            guard contextStart >= 0, contextStart + 1 < tokens.count,
                  closeParen >= contextStart + 2, tokens.indices.contains(closeParen),
                  case .softKeyword(.context) = tokens[contextStart].kind,
                  tokens[contextStart + 1].kind == .symbol(.lParen),
                  tokens[closeParen].kind == .symbol(.rParen)
            else {
                reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
                return nil
            }
            contextParameterRange = (contextStart + 2) ..< closeParen
        } else {
            contextParameterRange = nil
        }

        return FunctionTypePrefixPlan(
            kind: kind,
            bodyStart: startIndex,
            contextParameterRange: contextParameterRange,
            isSuspend: leadingSuspend || trailingSuspend
        )
    }

    static func functionTypeParenHeader(
        in tokens: [Token], from start: Int, diagnostics: DiagnosticEngine?
    ) -> FunctionTypeParenHeader? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: start, operation: .functionTypeParens, diagnostics: diagnostics
        ) else { return nil }
        let raw = encoded - 1
        switch raw {
        case 0:
            return .notOpen
        case 1:
            return .unterminated
        default:
            let closeValue = (raw >> 1) - 1
            guard let closeParen = Int(exactly: closeValue), tokens.indices.contains(closeParen),
                  tokens.indices.contains(start), closeParen >= start,
                  tokens[start].kind == .symbol(.lParen), tokens[closeParen].kind == .symbol(.rParen)
            else {
                reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
                return nil
            }
            let isFunction = raw & 1 == 1
            let hasArrow = closeParen + 1 < tokens.count && tokens[closeParen + 1].kind == .symbol(.arrow)
            guard isFunction == hasArrow else {
                reportUnavailable(diagnostics, at: tokens[start].rangeIfAvailable)
                return nil
            }
            return isFunction ? .function(closeParen: closeParen) : .grouped(closeParen: closeParen)
        }
    }

    static func functionTypeNullableSuffixEnd(
        in tokens: [Token], from start: Int, diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: start, operation: .functionTypeNullableSuffix, diagnostics: diagnostics
        ) else { return nil }
        let end = encoded - 1
        guard let index = Int(exactly: end), start <= index, index <= tokens.count else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
            return nil
        }
        return index
    }

    static func receiverFunctionTypeDelimiter(
        in tokens: [Token], from receiverEnd: Int, diagnostics: DiagnosticEngine?
    ) -> ReceiverFunctionTypeDelimiter? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: receiverEnd, operation: .receiverFunctionTypeDelimiter, diagnostics: diagnostics
        ) else { return nil }
        let raw = encoded - 1
        guard raw != 0 else { return nil }
        let parenValue = raw >> 1
        guard let parenStart = Int(exactly: parenValue), tokens.indices.contains(parenStart),
              parenStart > receiverEnd, tokens[parenStart].kind == .symbol(.lParen)
        else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(receiverEnd) ? tokens[receiverEnd].rangeIfAvailable : nil)
            return nil
        }
        return ReceiverFunctionTypeDelimiter(parenStart: parenStart, nullable: raw & 1 != 0)
    }

}
