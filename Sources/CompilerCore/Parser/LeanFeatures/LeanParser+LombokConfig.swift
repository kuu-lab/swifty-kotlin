extension LeanParser {
    private static func appendLombokConfigU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendLombokConfigString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendLombokConfigU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func readLombokConfigU64(_ bytes: [UInt8], at index: Int) -> UInt64? {
        guard index + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for offset in 0 ..< 8 {
            value |= UInt64(bytes[index + offset]) << UInt64(offset * 8)
        }
        return value
    }

    private static func readLombokConfigString(_ bytes: [UInt8], at index: Int) -> (String, Int)? {
        guard let count = readLombokConfigU64(bytes, at: index), count <= UInt64(Int.max) else { return nil }
        let end = index + 8 + Int(count)
        guard end <= bytes.count else { return nil }
        return (String(decoding: bytes[(index + 8) ..< end], as: UTF8.self), end)
    }

    /// Evaluates already-loaded lombok.config lines in file order through Lean.
    /// The packed output is `[valid] + seven booleans + prefix list + builder/log strings`.
    static func lombokConfig(files: [[String]]) -> (
        accessorsFluent: Bool,
        accessorsChain: Bool,
        accessorsPrefix: [String],
        getterNoIsPrefix: Bool,
        toStringIncludeFieldNames: Bool,
        toStringOnlyExplicitlyIncluded: Bool,
        equalsOnlyExplicitlyIncluded: Bool,
        builderClassName: String,
        logFieldName: String,
        logFieldIsStatic: Bool
    )? {
        var input: [UInt8] = []
        appendLombokConfigU64(&input, UInt64(files.count))
        for lines in files {
            appendLombokConfigU64(&input, UInt64(lines.count))
            for line in lines {
                appendLombokConfigString(&input, line)
            }
        }

        guard let result = runScan(
            LombokConfigInput(bytes: input),
            capacityBoost: input.count / 8 + 16
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8, byteCount >= 8 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        guard bytes[0] == 1 else { return nil }
        func boolAt(_ index: Int) -> Bool { bytes[index] != 0 }
        var position = 8
        guard let prefixCountWord = readLombokConfigU64(bytes, at: position), prefixCountWord <= UInt64(Int.max) else { return nil }
        position += 8
        var prefixes: [String] = []
        prefixes.reserveCapacity(Int(prefixCountWord))
        for _ in 0 ..< Int(prefixCountWord) {
            guard let prefix = readLombokConfigString(bytes, at: position) else { return nil }
            prefixes.append(prefix.0)
            position = prefix.1
        }
        guard let builder = readLombokConfigString(bytes, at: position),
              let logField = readLombokConfigString(bytes, at: builder.1),
              logField.1 == bytes.count
        else { return nil }
        return (
            accessorsFluent: boolAt(1),
            accessorsChain: boolAt(2),
            accessorsPrefix: prefixes,
            getterNoIsPrefix: boolAt(3),
            toStringIncludeFieldNames: boolAt(4),
            toStringOnlyExplicitlyIncluded: boolAt(5),
            equalsOnlyExplicitlyIncluded: boolAt(6),
            builderClassName: builder.0,
            logFieldName: logField.0,
            logFieldIsStatic: boolAt(7)
        )
    }
}
