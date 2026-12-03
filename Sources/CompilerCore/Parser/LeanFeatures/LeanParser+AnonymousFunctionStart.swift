import Foundation

extension LeanParser {
    private static let readFlatEncodedToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let kind = tokens[index].kind
        return tokenCode(kind).rawValue | (kind.isLabelName ? 512 : 0)
    }

    static func isAnonymousFunctionExpressionStart(
        tokens: ArraySlice<Token>, at startIndex: Int, diagnostics: DiagnosticEngine?
    ) -> Bool {
        guard tokens.indices.contains(startIndex) else { return false }
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens[startIndex].range)
            return false
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readFlatEncodedToken,
                    buffer.count, startIndex - tokens.startIndex, LookaheadOperation.anonymousFunction.rawValue, 0
                )
            }
        }
        if result == UInt.max {
            reportUnavailable(diagnostics, at: tokens[startIndex].range)
            return false
        }
        return result == 2
    }
}
