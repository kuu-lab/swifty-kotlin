import Foundation

extension LeanParser {
    static func dependencyRecompilation(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard !input.isEmpty, outputCapacity >= 0 else { return nil }
        guard let result = runScan(
            DependencyRecompilationInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.positions.count <= outputCapacity else { return nil }
        return result.positions.map { Int($0) }
    }
}
