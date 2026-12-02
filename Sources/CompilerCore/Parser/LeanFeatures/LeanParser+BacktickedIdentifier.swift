import Foundation

extension LeanParser {
    private static let scanBacktickedIdentifierEntry = featureSymbol("kswiftk_lean_parser_backticked_identifier", as: ScanBacktickedIdentifier.self)

    private typealias ScanBacktickedIdentifier = @convention(c) (UnsafeRawPointer, Int) -> UInt64

    static func scanBacktickedIdentifier(_ source: Data, _ bodyStart: Int) -> (end: Int, needsDiagnostic: Bool)? {
        guard let scanBacktickedIdentifierCall = scanBacktickedIdentifierEntry else { return nil }
        return source.withUnsafeBytes { buffer in
            guard bodyStart > 0, bodyStart <= buffer.count, let base = buffer.baseAddress else { return nil }
            let count = buffer.count - bodyStart
            let encoded = scanBacktickedIdentifierCall(base + bodyStart, count)
            let needsDiagnostic = encoded & 1 != 0
            guard encoded != UInt64.max, let width = Int(exactly: encoded >> 1), width <= count,
                  needsDiagnostic ? width == count : width > 0
            else {
                return nil
            }
            return (bodyStart + width, needsDiagnostic)
        }
    }
}
