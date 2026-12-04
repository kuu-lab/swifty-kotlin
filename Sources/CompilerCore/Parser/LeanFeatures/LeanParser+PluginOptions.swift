extension LeanParser {
    /// Parses length-prefixed frontend flags through the generated Lean scan
    /// binding. The packed result is `[byteCount] + little-endian byte words`.
    static func pluginOptionsPlan(_ bytes: [UInt8]) -> [UInt8]? {
        guard let result = runScan(
            PluginOptionsInput(bytes: bytes),
            capacityBoost: bytes.count / 4 + 64
        ), let byteCountWord = result.words.first,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return output
    }
}
