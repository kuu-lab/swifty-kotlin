import Foundation

extension LeanParser {
    static func syntheticSymbolEncode(kind: Int, originalSign: Int, magnitude: UInt64) -> UInt64? {
        guard let result = runScan(SyntheticSymbolSchemeInput(
            mode: 0,
            kind: UInt64(kind),
            originalSign: UInt64(originalSign),
            magnitude: magnitude
        ), capacityBoost: 2), result.words.count == 2, result.words[0] == 1,
              result.words[1] <= UInt64(Int32.max)
        else { return nil }
        return result.words[1]
    }

    static func syntheticSymbolDecode(sign: Int, magnitude: UInt64) -> (kind: Int, originalSign: Int, magnitude: Int)? {
        guard let result = runScan(SyntheticSymbolSchemeInput(
            mode: 1,
            kind: 0,
            originalSign: UInt64(sign),
            magnitude: magnitude
        ), capacityBoost: 4), result.words.count == 4, result.words[0] == 1,
              result.words[1] <= 8, result.words[2] <= 1, result.words[3] <= UInt64(Int32.max)
        else { return nil }
        return (kind: Int(result.words[1]), originalSign: Int(result.words[2]), magnitude: Int(result.words[3]))
    }
}
