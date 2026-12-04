import Foundation

extension LeanParser {
    /// Decodes the generated Lean `@JvmOverloads` plan. The word stream is
    /// `[planCount]`, followed by `[keptCount, omittedCount] + kept + omitted`
    /// for each wrapper in production order.
    static func jvmOverloadsPlans(defaults: [Bool]) -> [(kept: [Int], omitted: [Int])]? {
        var bytes = defaults.map { $0 ? UInt8(1) : UInt8(0) }
        let parameterCount = bytes.count
        // Quadratic wrapper streams are deliberately larger than the logical
        // boolean input. The input format carries ignored zero padding after
        // `parameterCount` bytes so the generated scan transport allocates
        // enough output words while Lean still reads only the logical prefix.
        let paddedCount = max(parameterCount, 8 * parameterCount * (parameterCount + 2))
        if paddedCount > bytes.count {
            bytes.append(contentsOf: repeatElement(0, count: paddedCount - bytes.count))
        }
        guard let result = runScan(JvmOverloadsPlanInput(bytes: bytes, parameterCount: UInt64(parameterCount))),
              let planCountWord = result.words.first,
              planCountWord <= UInt64(Int.max)
        else { return nil }
        let planCount = Int(planCountWord)
        var offset = 1
        var plans: [(kept: [Int], omitted: [Int])] = []
        plans.reserveCapacity(planCount)
        for _ in 0 ..< planCount {
            guard offset + 2 <= result.words.count else { return nil }
            guard result.words[offset] <= UInt64(Int.max),
                  result.words[offset + 1] <= UInt64(Int.max)
            else { return nil }
            let keptCount = Int(result.words[offset])
            let omittedCount = Int(result.words[offset + 1])
            offset += 2
            guard offset + keptCount + omittedCount <= result.words.count else { return nil }
            func indices(_ count: Int) -> [Int]? {
                var values: [Int] = []
                values.reserveCapacity(count)
                for _ in 0 ..< count {
                    let word = result.words[offset]
                    guard word <= UInt64(Int.max) else { return nil }
                    values.append(Int(word))
                    offset += 1
                }
                return values
            }
            guard let kept = indices(keptCount), let omitted = indices(omittedCount) else { return nil }
            let validPosition = { (index: Int) in index >= 0 && index < parameterCount }
            guard kept.allSatisfy(validPosition), omitted.allSatisfy(validPosition),
                  kept.count == Set(kept).count, omitted.count == Set(omitted).count,
                  Set(kept).isDisjoint(with: Set(omitted)),
                  (kept + omitted).sorted() == Array(0 ..< parameterCount),
                  kept == kept.sorted(), omitted == omitted.sorted()
            else { return nil }
            plans.append((kept: kept, omitted: omitted))
        }
        guard offset == result.words.count else { return nil }
        return plans
    }
}
