import Foundation

extension LeanParser {
    struct CompactMetadataStrings {
        let entryCount: UInt32
        let table: Data
        let indices: [UInt32]
    }

    static func compactMetadataStrings(_ fields: some Sequence<String?>) -> CompactMetadataStrings {
        var bytes: [UInt8] = []
        var fieldCount = 0
        func appendString(_ utf8: String.UTF8View) {
            var length = UInt32(utf8.count).littleEndian
            withUnsafeBytes(of: &length) { bytes.append(contentsOf: $0) }
            bytes.append(contentsOf: utf8)
        }

        for field in fields {
            fieldCount += 1
            guard let field else {
                bytes.append(0)
                continue
            }

            let utf8 = field.utf8
            if utf8.allSatisfy({ $0 < 128 }) {
                bytes.append(1)
                appendString(utf8)
                continue
            }

            // Swift String keys compare canonically equivalent spellings as equal.
            // The first spelling's original UTF-8 still belongs in the v3 table.
            let canonical = field.precomposedStringWithCanonicalMapping.utf8
            let hasCanonicalSpelling = utf8.elementsEqual(canonical)
            bytes.append(hasCanonicalSpelling ? 1 : 2)
            appendString(utf8)
            if !hasCanonicalSpelling {
                appendString(canonical)
            }
        }

        let input = CompactMetadataStringsInput(bytes: bytes, fieldCount: UInt64(fieldCount))
        let packedStart = fieldCount + 2
        guard let result = runScan(input, capacityBoost: fieldCount),
              result.words.count >= packedStart,
              let entryCount = UInt32(exactly: result.words[0]), entryCount > 0,
              let byteCount = UInt32(exactly: result.words[1]), byteCount >= 4,
              result.words.count - packedStart == (Int(byteCount) + 7) / 8
        else {
            preconditionFailure("Lean compact metadata string table encoding failed")
        }

        let table = result.words[packedStart...].map(\.littleEndian).withUnsafeBytes {
            Data($0.prefix(Int(byteCount)))
        }
        return CompactMetadataStrings(
            entryCount: entryCount,
            table: table,
            indices: result.words[2 ..< packedStart].map(UInt32.init)
        )
    }
}
