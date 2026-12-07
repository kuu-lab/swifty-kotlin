extension LeanParser {
    private typealias RawStringLineEndings = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?
    ) -> Int

    private static let rawStringLineEndingsEntry = featureSymbol(
        "kswiftk_lean_parser_normalize_raw_string_line_endings", as: RawStringLineEndings.self
    )

    static func normalizeRawStringLineEndings(_ value: String) -> String {
        guard value.utf8.contains(0x0D) else { return value }
        guard let normalize = rawStringLineEndingsEntry else {
            preconditionFailure("Lean raw string line ending normalization is unavailable")
        }
        var text = value
        return text.withUTF8 { input in
            let normalized = [UInt8](unsafeUninitializedCapacity: input.count) { output, initializedCount in
                let written = normalize(input.baseAddress, input.count, output.baseAddress)
                precondition((0 ... output.count).contains(written), "Lean returned an invalid normalized byte count")
                initializedCount = written
            }
            return String(decoding: normalized, as: UTF8.self)
        }
    }
}
