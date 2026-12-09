import Foundation

extension LeanParser {
    static func topLevelFunctionReachability(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard !input.isEmpty, outputCapacity >= 0 else { return nil }
        guard let result = runScan(
            TopLevelFunctionReachabilityInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.omitted.count <= outputCapacity else { return nil }
        return result.omitted.map { Int($0) }
    }
}
