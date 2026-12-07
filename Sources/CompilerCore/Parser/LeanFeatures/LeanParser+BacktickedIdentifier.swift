import Foundation

extension LeanParser {
    private typealias ScanBacktickedIdentifier = @convention(c) (UnsafeRawPointer?, Int, Int) -> UInt64

    private static let scanBacktickedIdentifierEntry = featureSymbol(
        "kswiftk_lean_parser_backticked_identifier_scan", as: ScanBacktickedIdentifier.self
    )

    static func scanBacktickedIdentifier(_ source: Data, _ bodyStart: Int) -> (end: Int, needsDiagnostic: Bool)? {
        guard let scan = scanBacktickedIdentifierEntry,
              bodyStart > 0, bodyStart <= source.count, source.count < Int.max else { return nil }
        let encoded = source.withUnsafeBytes { buffer in
            scan(buffer.baseAddress, buffer.count, bodyStart)
        }
        guard encoded != UInt64.max else { return nil }
        let end = Int(encoded >> 1)
        let needsDiagnostic = (encoded & 1) != 0
        if needsDiagnostic {
            guard end == source.count else { return nil }
        } else {
            guard bodyStart < end, end <= source.count else { return nil }
        }
        return (end, needsDiagnostic)
    }
}
