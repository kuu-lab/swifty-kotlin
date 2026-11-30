public enum LeanWasmBranchDepth {
    public static func depth(for label: Int32, in activeStack: [Int32]) -> Int? {
        LeanParser.wasmBranchDepth(for: label, in: activeStack)
    }
}
