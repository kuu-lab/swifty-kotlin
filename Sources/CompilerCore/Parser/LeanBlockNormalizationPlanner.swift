public enum LeanBlockNormalizationPlanner {
    public static func plan(kinds: [UInt8]) -> [Int]? {
        LeanParser.blockNormalizationPlan(kinds: kinds)
    }
}
