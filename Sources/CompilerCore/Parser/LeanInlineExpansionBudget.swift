public enum LeanInlineExpansionBudget {
    public static func evaluate(_ input: [UInt64]) -> [UInt64]? {
        LeanParser.inlineBudgetOperation(input)
    }
}
