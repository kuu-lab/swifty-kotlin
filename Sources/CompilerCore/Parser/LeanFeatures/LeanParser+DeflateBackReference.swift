extension LeanParser {
    struct DeflateBackReferenceCode {
        let base: Int
        let extraBitCount: Int
    }

    private typealias ReadDeflateBackReferenceTables =
        @convention(c) (UnsafeMutablePointer<UInt64>, Int) -> UInt64

    static let deflateBackReferenceTables: (lengths: [DeflateBackReferenceCode?], distances: [DeflateBackReferenceCode?])? = {
        guard let readTables = featureSymbol(
            "kswiftk_lean_parser_deflate_back_reference_tables", as: ReadDeflateBackReferenceTables.self
        ) else { return nil }

        let lengthSymbolCount = 288
        let distanceSymbolCount = 32
        var words = [UInt64](repeating: 0, count: 2 * (lengthSymbolCount + distanceSymbolCount))
        let count = words.withUnsafeMutableBufferPointer { readTables($0.baseAddress!, $0.count) }
        guard count == UInt64(words.count) else { return nil }

        let entries: [DeflateBackReferenceCode?] = stride(from: 0, to: words.count, by: 2).map { index in
            guard words[index] > 0 else { return nil }
            return DeflateBackReferenceCode(base: Int(words[index]), extraBitCount: Int(words[index + 1]))
        }
        return (Array(entries.prefix(lengthSymbolCount)), Array(entries.suffix(distanceSymbolCount)))
    }()
}
