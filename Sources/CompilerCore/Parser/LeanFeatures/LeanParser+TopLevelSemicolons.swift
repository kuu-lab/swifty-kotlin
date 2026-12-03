import Foundation

extension LeanParser {
    private static let topLevelSemicolonSpanEntry = featureSymbol(
        "kswiftk_lean_parser_top_level_semicolon_span", as: TopLevelSemicolonSpan.self
    )

    private typealias TopLevelSemicolonSpan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readTopLevelSemicolonToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Removes semicolons at brace depth zero one span at a time, keeping
    /// semicolons inside braces. Mirrors the legacy brace-depth filter.
    /// Returns nil when the Lean scan is unavailable.
    static func filterTopLevelSemicolonsLean(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Token]? {
        guard !tokens.isEmpty else { return [] }
        guard let spanCall = topLevelSemicolonSpanEntry else {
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
                        UnsafeMutableRawPointer(mutating: state), readTopLevelSemicolonToken,
                        buffer.count, offset
                    )
                    guard result > 0, let end = Int(exactly: result - 1),
                          end >= offset, end <= buffer.count,
                          end == buffer.count || buffer[end].kind == .symbol(.semicolon)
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
