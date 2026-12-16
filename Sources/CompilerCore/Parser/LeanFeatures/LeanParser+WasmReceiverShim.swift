package func selectWasmReceiverShimWithLean(
    owner: [String], member: String, argumentCount: Int
) -> String? {
    guard let arity = UInt64(exactly: argumentCount) else { return nil }
    var bytes = Array(member.utf8)
    let memberSize = UInt64(bytes.count)
    bytes.append(contentsOf: owner.joined(separator: ".").utf8)
    // A single identifier containing a dot must not masquerade as package + class.
    let input = WasmReceiverShimInput(
        bytes: bytes, memberSize: memberSize, ownerComponents: UInt64(owner.count), arity: arity
    )
    guard let result = LeanParser.runScan(input, capacityBoost: 48) else {
        preconditionFailure("Lean Wasm receiver shim selection is unavailable")
    }
    guard !result.words.isEmpty else { return nil }
    return String(decoding: result.words.map(UInt8.init), as: UTF8.self)
}
