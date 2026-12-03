import Foundation

extension LeanParser {
    private static let braceBodyEntry = featureSymbol(
        "kswiftk_lean_parser_brace_body", as: ScanBraceBody.self
    )

    private typealias ScanBraceBody = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, Int
    ) -> UInt64

    private static let readBraceBodyToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Scans a brace body whose opening brace is the first token of `tokens`.
    /// Returns the body end, the cursor after the scan (rewound to the opening
    /// when `rewindIfUnclosed` and the body never closes), and whether the
    /// braces balanced.
    static func scanBraceBody(
        _ tokens: ArraySlice<Token>, rewindIfUnclosed: Bool, diagnostics: DiagnosticEngine?
    ) -> (bodyEnd: Int, cursor: Int, balanced: Bool)? {
        guard let scanCall = braceBodyEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scanCall(
                    UnsafeMutableRawPointer(mutating: state), readBraceBodyToken,
                    buffer.count, 0, rewindIfUnclosed ? 1 : 0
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
}
