import Foundation

extension LeanParser {
    static func astModifierPlan(_ input: [UInt64]) -> [UInt64]? {
        let occurrenceCount = input.count - 1
        guard occurrenceCount > 0, occurrenceCount <= Int.max / 6 else { return nil }
        guard let result = runScan(
            ASTModifiersInput(words: Array(input.dropFirst()), site: input[0]),
            capacityBoost: occurrenceCount * 6
        ) else { return nil }
        guard result.status == 0 else { return nil }
        return Array(result.triples)
    }
}
