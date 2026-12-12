public enum LeanKTypeEnclosingArgumentOrderPlanner {
    /// Positions into the storage-order enclosing type argument list, in
    /// reflection order. The Lean side reorders owner tiles innermost-first
    /// and emits the unattributed leading remainder last; the result is
    /// always a permutation of `0 ..< enclosingArgumentCount` of exactly that
    /// length, so applying the plan is a plain gather.
    public static func reflectionOrder(
        ownerArities: [Int],
        enclosingArgumentCount: Int
    ) -> [Int]? {
        guard enclosingArgumentCount >= 0, ownerArities.allSatisfy({ $0 >= 0 }) else { return nil }
        let input = KTypeEnclosingArgumentOrderInput(
            ownerArities: ownerArities.map { UInt64($0) },
            enclosingArgumentCount: UInt64(enclosingArgumentCount)
        )
        // The plan length equals the storage element count, which the input
        // word count does not bound in the remainder case (all-skipped
        // owners), so the scan capacity is boosted by the element count.
        guard let result = LeanParser.runScan(input, capacityBoost: enclosingArgumentCount) else {
            return nil
        }
        let plan = result.order
        guard plan.count == enclosingArgumentCount else { return nil }
        return plan.map { Int($0) }
    }

    public static func authoritativeReflectionOrder(
        ownerArities: [Int],
        enclosingArgumentCount: Int
    ) -> [Int] {
        requireLeanResult(reflectionOrder(
            ownerArities: ownerArities,
            enclosingArgumentCount: enclosingArgumentCount
        ))
    }
}
