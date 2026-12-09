extension LeanParser {
    private static func appendLombokAccessorU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendLombokAccessorString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendLombokAccessorU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func readLombokAccessorU64(_ bytes: [UInt8], at index: Int) -> UInt64? {
        guard index + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for offset in 0 ..< 8 {
            value |= UInt64(bytes[index + offset]) << UInt64(offset * 8)
        }
        return value
    }

    private static func readLombokAccessorString(_ bytes: [UInt8], at index: Int) -> (String, Int)? {
        guard let count = readLombokAccessorU64(bytes, at: index), count <= UInt64(Int.max) else { return nil }
        let end = index + 8 + Int(count)
        guard end <= bytes.count else { return nil }
        return (String(decoding: bytes[(index + 8) ..< end], as: UTF8.self), end)
    }

    /// Returns getter and setter names planned by Lean. The scan output is a
    /// packed byte stream `[valid] + frame(base) + frame(getter) + frame(setter)`, where each
    /// frame is a little-endian byte count followed by UTF-8 bytes.
    static func lombokAccessorNames(
        propertyName: String,
        prefixes: [String],
        isBoolean: Bool,
        fluent: Bool,
        noIsPrefix: Bool
    ) -> (base: String, getter: String, setter: String)? {
        var input: [UInt8] = []
        appendLombokAccessorString(&input, propertyName)
        appendLombokAccessorU64(&input, UInt64(prefixes.count))
        for prefix in prefixes {
            appendLombokAccessorString(&input, prefix)
        }
        input.append(isBoolean ? 1 : 0)
        input.append(fluent ? 1 : 0)
        input.append(noIsPrefix ? 1 : 0)

        guard let result = runScan(
            LombokAccessorNamesInput(bytes: input),
            capacityBoost: input.count / 4 + 16
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8, byteCount >= 1 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        guard bytes[0] == 1,
              let base = readLombokAccessorString(bytes, at: 1),
              let getter = readLombokAccessorString(bytes, at: base.1),
              let setter = readLombokAccessorString(bytes, at: getter.1),
              setter.1 == bytes.count
        else { return nil }
        return (base.0, getter.0, setter.0)
    }
}
