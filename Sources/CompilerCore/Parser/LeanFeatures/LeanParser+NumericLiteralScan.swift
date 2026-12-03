import Foundation

extension LeanParser {
    private typealias ScanNumericHeader = @convention(c) (UnsafeRawPointer, Int, Int, Int) -> UInt64
    private typealias ScanNumericDiag = @convention(c) (UnsafeRawPointer, Int, Int, Int, Int) -> UInt64

    private static let scanNumericHeaderEntry = featureSymbol(
        "kswiftk_lean_parser_numeric_literal_scan_header", as: ScanNumericHeader.self
    )
    private static let scanNumericDiagEntry = featureSymbol(
        "kswiftk_lean_parser_numeric_literal_scan_diag", as: ScanNumericDiag.self
    )

    struct NumericLiteralScan {
        var kind: Int
        var endPos: Int
        var diags: [(code: Int, variant: Int, start: Int, end: Int)]
    }

    static func scanNumericLiteral(_ bytes: Data, start: Int, cursor: Int) -> NumericLiteralScan? {
        guard let headerCall = scanNumericHeaderEntry,
              let diagCall = scanNumericDiagEntry,
              start >= 0, cursor >= start, cursor < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            let header = headerCall(base, buffer.count, start, cursor)
            guard header != UInt64.max else { return nil }
            let endPos = Int(header >> 12)
            let kind = Int((header >> 8) & 0xF)
            let diagCount = Int(header & 0xFF)
            guard endPos >= start, endPos <= buffer.count, diagCount < 64 else { return nil }
            var diags: [(code: Int, variant: Int, start: Int, end: Int)] = []
            diags.reserveCapacity(diagCount)
            for index in 0 ..< diagCount {
                let packed = diagCall(base, buffer.count, start, cursor, index)
                guard packed != UInt64.max else { return nil }
                diags.append((
                    code: Int((packed >> 56) & 0xF),
                    variant: Int(packed >> 60),
                    start: Int((packed >> 28) & 0x0FFFFFFF),
                    end: Int(packed & 0x0FFFFFFF)
                ))
            }
            return NumericLiteralScan(kind: kind, endPos: endPos, diags: diags)
        }
    }
}
