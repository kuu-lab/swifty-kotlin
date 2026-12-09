extension LeanParser {
    static func canonicalizeMangledTypeParameterIDs(_ bytes: [UInt8]) -> [UInt8]? {
        // Each token consumes at least two bytes, and its canonical index can add digits.
        let maximumTokenCount = bytes.count / 2
        let extraDigitsPerToken = String(maximumTokenCount).utf8.count - 1
        let (extraBytes, overflow) = maximumTokenCount.multipliedReportingOverflow(by: extraDigitsPerToken)
        guard !overflow,
              let result = runScan(MangledTypeParameterIDsInput(bytes: bytes), capacityBoost: extraBytes / 8 + 1),
              let byteCountWord = result.words.first,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        let packedWordCount = byteCount / 8 + (byteCount % 8 == 0 ? 0 : 1)
        guard result.words.count == 1 + packedWordCount else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return output
    }
}
