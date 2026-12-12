package enum WasmUnsignedRangeReceiver {
    case uint
    case ubyte
    case ushort
    case ulong
    case nominal([String])
}

package func selectWasmUnsignedRangeIntrinsicWithLean(
    receiver: WasmUnsignedRangeReceiver,
    member: String,
    argumentCount: Int
) -> String? {
    guard let arity = UInt64(exactly: argumentCount) else { return nil }
    var bytes = Array(member.utf8)
    let memberByteCount = UInt64(bytes.count)
    let tag: UInt8
    var ownerComponentCount: UInt64 = 0
    switch receiver {
    case .uint: tag = 1
    case .ubyte: tag = 2
    case .ushort: tag = 3
    case .ulong: tag = 4
    case let .nominal(components):
        tag = 5
        // A dot inside a component must not match a package or owner separator.
        ownerComponentCount = UInt64(components.count)
        bytes.append(contentsOf: components.joined(separator: ".").utf8)
    }

    guard let result = LeanParser.runScan(WasmUnsignedRangeIntrinsicInput(
        bytes: bytes,
        memberByteCount: memberByteCount,
        receiverTag: tag,
        ownerComponentCount: ownerComponentCount,
        arity: arity
    )) else {
        preconditionFailure("Lean Wasm unsigned range intrinsic selection is unavailable")
    }
    guard !result.words.isEmpty else { return nil }
    return String(decoding: result.words.map(UInt8.init), as: UTF8.self)
}
