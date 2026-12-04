extension LeanParser {
    private typealias ScanOptInMarkerNames = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?
    ) -> Int

    private static let scanOptInMarkerNamesEntry = featureSymbol(
        "kswiftk_lean_parser_scan_opt_in_marker_names", as: ScanOptInMarkerNames.self
    )

    static func optInMarkerNames(in values: [String]) -> [String] {
        var input = values.joined(separator: ";")
        guard !input.isEmpty else { return [] }
        guard let scan = scanOptInMarkerNamesEntry else {
            preconditionFailure("Lean OptIn marker name scanning is unavailable")
        }
        return input.withUTF8 { bytes in
            var output = [UInt8](repeating: 0, count: bytes.count)
            let count = output.withUnsafeMutableBufferPointer {
                scan(bytes.baseAddress, bytes.count, $0.baseAddress)
            }
            precondition(count >= 0 && count <= output.count, "Lean OptIn marker name scanning failed")
            return output.prefix(count).split(separator: UInt8(ascii: "\n")).map {
                String(decoding: $0, as: UTF8.self)
            }
        }
    }
}
