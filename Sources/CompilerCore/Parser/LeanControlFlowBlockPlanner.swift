public enum LeanControlFlowBlockPlanner {
    public static func plan(_ input: [UInt64]) -> [UInt64]? {
        LeanParser.controlFlowBlocks(input)
    }
}
