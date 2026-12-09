import Foundation

extension LeanParser {
    static func klibStoredBlock(_ input: [UInt64], outputCapacity: Int = 6) -> [UInt64]? {
        guard input.count == 8, outputCapacity >= 0 else { return nil }
        guard let result = runWordBatch([KlibStoredBlockInput(
            bitCount: input[0],
            index: input[1],
            inputCount: input[2],
            outputRemaining: input[3],
            lenLo: input[4],
            lenHi: input[5],
            nlenLo: input[6],
            nlenHi: input[7]
        )])?.first else { return nil }
        if result.status == 0 {
            let values = [result.status, result.alignedPosition, result.length, result.copyStart, result.copyEnd, result.nextPosition]
            guard values.count <= outputCapacity else { return nil }
            return values
        }
        guard result.status <= 3, 1 <= outputCapacity else { return nil }
        return [result.status]
    }
}
