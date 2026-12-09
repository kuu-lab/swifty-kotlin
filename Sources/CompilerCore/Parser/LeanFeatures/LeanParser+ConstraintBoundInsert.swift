import Foundation

extension LeanParser {
    static func constraintBoundInsert(input: [UInt64], capacity: Int) -> [UInt64]? {
        guard let result = runScan(
            ConstraintBoundInsertInput(words: input),
            capacityBoost: capacity + 4
        ), result.valid != 0, result.output.count <= capacity else { return nil }
        return result.output
    }
}
