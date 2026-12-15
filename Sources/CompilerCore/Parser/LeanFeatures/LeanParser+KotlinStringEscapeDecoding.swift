import RuntimeABI

extension LeanParser {
    static func decodeKotlinStringEscapes(_ raw: String) -> String {
        guard raw.utf8.contains(0x5C) else { return KotlinStringSurrogateEncoding.encode(raw) }

        // The legacy escape decoder measured lookahead in Swift Characters.
        var indices: [String.Index] = []
        var graphemes: [UInt8] = []
        var backslashCount = 0
        for index in raw.indices {
            let ascii = raw[index].asciiValue ?? 0xFF
            indices.append(index)
            graphemes.append(ascii)
            if ascii == 0x5C {
                backslashCount += 1
            }
        }
        indices.append(raw.endIndex)

        guard let plan = runScan(
            KotlinStringEscapeDecodingInput(graphemes: graphemes),
            capacityBoost: 3 * backslashCount
        ) else {
            preconditionFailure("Lean Kotlin string escape decoding is unavailable")
        }

        let edits = plan.edits
        precondition(edits.count.isMultiple(of: 3), "Lean returned an incomplete string escape edit")
        var result = ""
        result.reserveCapacity(raw.utf8.count)
        var cursor = 0
        // Each edit is a half-open grapheme range and a scalar, or 0x110000 for deletion.
        for offset in stride(from: 0, to: edits.count, by: 3) {
            let start = Int(edits[offset])
            let end = Int(edits[offset + 1])
            precondition(
                cursor <= start && start < end && end < indices.count,
                "Lean returned an invalid string escape range"
            )
            if cursor < start {
                result += KotlinStringSurrogateEncoding.encode(String(raw[indices[cursor] ..< indices[start]]))
            }

            let scalar = edits[offset + 2]
            if let unit = UInt16(exactly: scalar) {
                result += KotlinStringSurrogateEncoding.fromUTF16CodeUnits([unit])
            } else if scalar != 0x110000 {
                guard let scalarValue = UInt32(exactly: scalar), let value = UnicodeScalar(scalarValue) else {
                    preconditionFailure("Lean returned an invalid string escape scalar")
                }
                result.unicodeScalars.append(value)
            }
            cursor = end
        }
        result += KotlinStringSurrogateEncoding.encode(String(raw[indices[cursor]...]))
        return result
    }
}
