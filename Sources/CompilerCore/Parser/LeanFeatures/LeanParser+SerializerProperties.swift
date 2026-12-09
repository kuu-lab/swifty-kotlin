import Foundation

extension LeanParser {
    static func serializerProperties(_ input: [UInt64]) -> [(nameId: UInt64, shaped: [UInt8]?)]? {
        guard let result = runScan(
            SerializerPropertiesInput(words: input),
            capacityBoost: input.count + 4096
        ) else { return nil }
        let output = result.words
        guard output.count >= 1 else { return nil }
        let count = Int(output[0])
        var result2: [(nameId: UInt64, shaped: [UInt8]?)] = []
        var pos = 1
        for _ in 0 ..< count {
            guard pos + 3 <= output.count else { return nil }
            let nameId = output[pos]
            let shapedFlag = output[pos + 1]
            let byteCount = Int(output[pos + 2])
            pos += 3
            if shapedFlag == 1 {
                guard pos + byteCount <= output.count else { return nil }
                result2.append((nameId, (0 ..< byteCount).map { UInt8(output[pos + $0]) }))
                pos += byteCount
            } else {
                result2.append((nameId, nil))
            }
        }
        return result2
    }
}
