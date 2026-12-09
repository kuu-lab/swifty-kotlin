import Foundation

extension LeanParser {
    /// Serializes one flattened Android XML event stream through the generated
    /// Lean scan binding. The packed result is `[byteCount] + byte words`.
    static func androidXMLSerializedDocument(events bytes: [UInt8], capacityBoost: Int) -> String? {
        guard let result = runScan(
            AndroidXMLSerializationInput(bytes: bytes),
            capacityBoost: capacityBoost
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max) else {
            return nil
        }
        let byteCount = Int(byteCountWord)
        guard byteCount > 0, result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return String(decoding: output, as: UTF8.self)
    }
}
