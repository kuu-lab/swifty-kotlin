import Foundation

extension LeanParser {
    private static let delegateSemicolonSpanEntry = featureSymbol(
        "kswiftk_lean_parser_delegate_semicolon_span", as: DelegateSemicolonSpan.self
    )

    private typealias DelegateSemicolonSpan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readDelegateSemicolonToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Removes entry-level semicolons from a delegate expression while keeping
    /// semicolons that belong to nested groups or delegate bodies. Each span
    /// is scanned in Lean; after a dropped semicolon the group depth restarts,
    /// matching the statement boundary that ended the expression.
    static func filterDelegateExpressionSemicolons(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Token]? {
        guard !tokens.isEmpty else { return [] }
        guard let spanCall = delegateSemicolonSpanEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                var retained: [Token] = []
                retained.reserveCapacity(buffer.count)
                var offset = 0
                while offset < buffer.count {
                    let result = spanCall(
                        UnsafeMutableRawPointer(mutating: state), readDelegateSemicolonToken,
                        buffer.count, offset
                    )
                    guard result > 0, let end = Int(exactly: result - 1),
                          end >= offset, end <= buffer.count
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return nil
                    }
                    retained.append(contentsOf: buffer[offset..<end])
                    if end == buffer.count { break }
                    offset = end + 1
                }
                return retained
            }
        }
    }
}
