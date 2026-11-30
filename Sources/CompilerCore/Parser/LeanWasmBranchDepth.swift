public enum LeanWasmBranchDepth {
    public static func depth(for label: Int32, in activeStack: [Int32]) throws -> Int? {
        try LeanParser.wasmBranchDepth(for: label, in: activeStack)
    }
}
