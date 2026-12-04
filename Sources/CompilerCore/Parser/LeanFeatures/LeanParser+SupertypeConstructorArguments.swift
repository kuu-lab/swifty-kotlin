import Foundation

extension LeanParser {
    private static let constructorArgumentEndEntry = featureSymbol(
        "kswiftk_lean_parser_supertype_constructor_argument_end", as: ConstructorArgumentEnd.self
    )

    private typealias ConstructorArgumentEnd = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readConstructorArgumentToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Splits constructor-argument tokens at top-level commas, keeping commas
    /// nested inside groups, angle brackets, and object literal headers.
    /// Returns empty ranges for empty arguments so the caller can diagnose
    /// them, or an empty array when the Lean scan is unavailable.
    static func supertypeConstructorArgumentRanges(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Range<Int>] {
        guard !tokens.isEmpty else { return [] }
        guard let endCall = constructorArgumentEndEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return []
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                var ranges: [Range<Int>] = []
                var offset = 0
                while offset < buffer.count {
                    let result = endCall(
                        UnsafeMutableRawPointer(mutating: state), readConstructorArgumentToken,
                        buffer.count, offset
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
}
