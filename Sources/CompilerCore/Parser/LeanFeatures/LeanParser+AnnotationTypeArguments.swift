extension LeanParser {
    private static let annotationTypeArgumentEndEntry = featureSymbol(
        "kswiftk_lean_parser_annotation_type_argument_end", as: ScanAnnotationTypeArgumentEnd.self
    )

    private typealias ScanAnnotationTypeArgumentEnd = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    static func annotationTypeArgumentRanges(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Range<Int>]? {
        guard !tokens.isEmpty else { return [] }
        guard let scan = annotationTypeArgumentEndEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state -> [Range<Int>]? in
                var ranges: [Range<Int>] = []
                var offset = 0
                while offset < buffer.count {
                    let result = scan(
                        UnsafeMutableRawPointer(mutating: state), readBalancedDelimiterToken, buffer.count, offset
                    )
                    guard let end = Int(exactly: result), end >= offset, end <= buffer.count,
                          end == buffer.count || buffer[end].kind == .symbol(.comma)
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return nil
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
