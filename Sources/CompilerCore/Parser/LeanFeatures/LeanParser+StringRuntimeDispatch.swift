extension LeanParser {
    static func stringRuntimeCall(memberName: String, arity: Int) -> MemberRuntimeCallSpec? {
        let result = requireLeanResult(runScan(StringRuntimeDispatchInput(
            member: Array(memberName.utf8),
            arity: UInt64(bitPattern: Int64(arity))
        )))
        guard !result.linkNameBytes.isEmpty else { return nil }
        return MemberRuntimeCallSpec(
            runtimeLinkName: String(decoding: result.linkNameBytes.map(UInt8.init), as: UTF8.self),
            canThrow: result.canThrow
        )
    }
}
