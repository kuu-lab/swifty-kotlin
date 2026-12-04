import Foundation

extension LeanParser {
    /// Decodes `[selectedCount, requirementIndex, level, ...]` from Lean.
    static func optInFirstDiagnostics(
        bytes: [UInt8],
        requirementCount: Int
    ) -> [(index: Int, level: Int)]? {
        guard let result = runScan(OptInFirstDiagnosticsInput(
            bytes: bytes,
            requirementCount: UInt64(requirementCount)
        ), capacityBoost: requirementCount * 2 + 2), let countWord = result.words.first,
              countWord <= UInt64(Int.max)
        else { return nil }
        let count = Int(countWord)
        guard result.words.count == count * 2 + 1 else { return nil }
        var plan: [(index: Int, level: Int)] = []
        plan.reserveCapacity(count)
        for offset in 0 ..< count {
            let indexWord = result.words[offset * 2 + 1]
            let levelWord = result.words[offset * 2 + 2]
            guard indexWord <= UInt64(Int.max), levelWord <= 1 else { return nil }
            plan.append((index: Int(indexWord), level: Int(levelWord)))
        }
        return plan
    }
}
