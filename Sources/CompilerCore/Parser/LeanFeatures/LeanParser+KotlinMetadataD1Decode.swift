import Foundation

extension LeanParser {
    static func kotlinMetadataD1Decode(units: [UInt16]) -> [UInt8]? {
        var input: [UInt8] = []
        func appendUInt64LE(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                input.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
            }
        }
        appendUInt64LE(UInt64(units.count))
        for unit in units { appendUInt64LE(UInt64(unit)) }

        guard let result = runScan(KotlinMetadataD1DecodeInput(bytes: input), capacityBoost: 16),
              let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            output.append(UInt8(truncatingIfNeeded: result.words[1 + index / 8] >> UInt64((index % 8) * 8)))
        }
        return output
    }
}
