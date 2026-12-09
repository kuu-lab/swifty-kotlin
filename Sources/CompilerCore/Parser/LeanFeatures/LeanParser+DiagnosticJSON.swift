import Foundation

extension LeanParser {
    private typealias QuoteDiagnosticJSON = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let quoteDiagnosticJSONEntry = featureSymbol(
        "kswiftk_lean_parser_quote_diagnostic_json", as: QuoteDiagnosticJSON.self
    )

    static func quoteDiagnosticJSON(_ value: String) -> String? {
        guard let quote = quoteDiagnosticJSONEntry else { return nil }
        var value = value
        return value.withUTF8 { bytes in
            var count = 0
            guard let output = quote(bytes.baseAddress, bytes.count, &count) else { return nil }
            defer { free(output) }
            return String(decoding: UnsafeBufferPointer(start: output, count: count), as: UTF8.self)
        }
    }
}
