extension LeanParser {
    static func fnv1a64(state: UInt64, bytes: [UInt8]) -> UInt64? {
        runScan(FNV1a64Input(
            words: littleEndianWords(bytes),
            byteCount: UInt64(bytes.count),
            state: state
        ))?.state
    }

    private static func littleEndianWords(_ bytes: [UInt8]) -> [UInt64] {
        var words: [UInt64] = []
        words.reserveCapacity((bytes.count + 7) / 8)
        bytes.withUnsafeBytes { raw in
            var offset = 0
            while offset + 8 <= raw.count {
                words.append(UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)))
                offset += 8
            }
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while offset < raw.count {
                word |= UInt64(raw[offset]) << shift
                offset += 1
                shift += 8
            }
            if shift != 0 {
                words.append(word)
            }
        }
        return words
    }
}
