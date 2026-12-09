import Foundation

extension LeanParser {
    static func klibLambdaCaptures(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard input.count >= 6, outputCapacity >= 0 else { return nil }
        guard let scanResult = runScan(
            KlibLambdaCapturesInput(words: input),
            capacityBoost: outputCapacity + 4
        ), scanResult.valid != 0, scanResult.captures.count <= outputCapacity else { return nil }
        var result: [Int] = []
        result.reserveCapacity(scanResult.captures.count)
        for word in scanResult.captures {
            guard let value = Int(exactly: word) else { return nil }
            result.append(value)
        }
        return result
    }
}
