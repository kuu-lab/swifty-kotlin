import Foundation

public enum LeanMethodUpperBoundSetPlanner {
    /// Order-independent matching of upper-bound sets. `equivalentPairs`
    /// holds every ordered pair (lhs, rhs) — lhs from the first set, rhs from
    /// the second — for which the type-equivalence oracle holds.
    public static func matchSets(
        _ source: [[UInt64]],
        _ target: [[UInt64]],
        equivalentPairs: [(UInt64, UInt64)]
    ) -> Bool {
        guard source.count == target.count else { return false }
        var input: [UInt64] = [UInt64(equivalentPairs.count)]
        for (a, b) in equivalentPairs {
            input.append(a)
            input.append(b)
        }
        input.append(UInt64(source.count))
        for index in source.indices {
            input.append(UInt64(source[index].count))
            input.append(contentsOf: source[index])
            input.append(UInt64(target[index].count))
            input.append(contentsOf: target[index])
        }
        guard let result = LeanParser.runScan(MethodUpperBoundSetsInput(words: input)), result.valid != 0 else {
            preconditionFailure("LeanMethodUpperBoundSetPlanner did not return a valid result")
        }
        return result.matched != 0
    }
}
