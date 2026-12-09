import Foundation

extension LeanParser {
    static func declarationInvalidation(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard !input.isEmpty, outputCapacity >= 0 else { return nil }
        guard let result = runScan(
            DeclarationInvalidationInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.invalidated.count <= outputCapacity else { return nil }
        return result.invalidated.map { Int($0) }
    }
}
