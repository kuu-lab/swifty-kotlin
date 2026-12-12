extension LeanParser {
    /// Runs the generated typed word bridge. The flat input is a partial Sema
    /// graph; Lean decides whether it is sufficient or names the next symbol
    /// that must be materialized.
    static func kclassAncestorRegistrationPlan(
        values: [UInt64],
        capacityBoost: Int
    ) -> KClassAncestorRegistrationResult? {
        runScan(
            KClassAncestorRegistrationInput(values: values),
            capacityBoost: capacityBoost
        )
    }
}
