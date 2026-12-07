import Foundation

extension LeanParser {
    private static let scanBalancedDelimiterEntry = featureSymbol("kswiftk_lean_parser_scan_balanced_delimiter", as: ScanBalancedDelimiter.self)

    private typealias ScanBalancedDelimiter = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, UInt8, UInt8
    ) -> UInt64

    private static let readBalancedDelimiterToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return tokenCode(tokens[index].kind).rawValue
    }

    enum BalancedDelimiterScan: Equatable {
        case missingOpen
        case matched(closeIndex: Int)
        case exhausted(endIndex: Int)
    }

    static func scanBalancedDelimiter(
        in tokens: [Token], from startIndex: Int, open: TokenKind, close: TokenKind,
        diagnostics: DiagnosticEngine?
    ) -> BalancedDelimiterScan? {
        guard startIndex >= 0, startIndex <= tokens.endIndex else { return .missingOpen }
        guard let scanBalancedDelimiterCall = scanBalancedDelimiterEntry else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(startIndex) ? tokens[startIndex].range : nil)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scanBalancedDelimiterCall(
                    UnsafeMutableRawPointer(mutating: state), readBalancedDelimiterToken,
                    buffer.count, startIndex,
                    UInt8(tokenCode(open).rawValue), UInt8(tokenCode(close).rawValue)
                )
            }
        }
        guard result != UInt64.max,
              let endIndex = Int(exactly: result >> 2)
        else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(startIndex) ? tokens[startIndex].range : nil)
            return nil
        }
        switch result & 3 {
        case 0 where result == 0:
            return .missingOpen
        case 1 where tokens.indices.contains(endIndex) && tokens[endIndex].kind == close:
            return .matched(closeIndex: endIndex)
        case 2 where endIndex == tokens.endIndex:
            return .exhausted(endIndex: endIndex)
        default:
            reportUnavailable(diagnostics, at: tokens.indices.contains(startIndex) ? tokens[startIndex].range : nil)
            return nil
        }
    }

    private static let contextParameterFunctionOffsetEntry = featureSymbol(
        "kswiftk_lean_parser_context_parameter_function_offset", as: ContextParameterFunctionOffset.self
    )

    private typealias ContextParameterFunctionOffset = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int
    ) -> UInt64

    static func contextParameterFunctionOffset(
        in tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard let scan = contextParameterFunctionOffsetEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(UnsafeMutableRawPointer(mutating: state), readBalancedDelimiterToken, buffer.count)
            }
        }
        if result == 0 { return nil }
        guard let offset = Int(exactly: result), offset < tokens.count else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return offset
    }
}
