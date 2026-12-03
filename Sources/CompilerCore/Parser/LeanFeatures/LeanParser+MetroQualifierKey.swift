import Foundation

extension LeanParser {
    /// Canonicalizes one serialized Metro qualifier annotation through the
    /// generated Lean scan binding. The packed result is
    /// `[byteCount] + little-endian byte words`; an empty result means the
    /// serialized input was rejected and the caller uses its fallback.
    static func metroQualifierKey(_ bytes: [UInt8]) -> [UInt8]? {
        guard let result = runScan(MetroQualifierKeyInput(bytes: bytes)),
              let byteCountWord = result.words.first,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard byteCount > 0, result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return output
    }
}
