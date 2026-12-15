package func selectWasmStringShimWithLean(
    name: String,
    argumentCount: Int,
    isChar: Bool
) -> String? {
    guard let arity = UInt64(exactly: argumentCount) else { return nil }
    let input = WasmStringShimInput(bytes: Array(name.utf8), arity: arity, isChar: isChar)
    guard let result = LeanParser.runScan(input, capacityBoost: 64) else {
        preconditionFailure("Lean Wasm string shim selection is unavailable")
    }
    guard !result.words.isEmpty else { return nil }
    return String(decoding: result.words.map(UInt8.init), as: UTF8.self)
}
