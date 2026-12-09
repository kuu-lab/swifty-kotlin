extension LeanParser {
    static func erasedBridgeCheck(
        bytes: [UInt8],
        nodeCount: Int,
        startRaw: UInt32,
        acceptsNullMode: Bool
    ) -> (acceptsNull: Bool, checkTypeRaw: UInt32?)? {
        guard let result = runScan(ErasedBridgeChecksInput(
            bytes: bytes,
            nodeCount: UInt64(nodeCount),
            startRaw: UInt64(startRaw),
            mode: acceptsNullMode ? 0 : 1
        )), result.words.count == 3 else { return nil }
        let accepts = result.words[0]
        let hasType = result.words[1]
        let raw = result.words[2]
        guard accepts <= 1, hasType <= 1, raw <= UInt64(UInt32.max) else { return nil }
        return (accepts == 1, hasType == 1 ? UInt32(raw) : nil)
    }

    static func erasedBridgeCastPlan(
        _ input: ErasedBridgeCastPlanInput
    ) -> (target: TypeID, dispatchBound: TypeID, targetNullable: Bool)? {
        let words = requireLeanResult(runScan(input)).words
        if words.isEmpty { return nil }
        guard words.count == 3,
              let target = UInt32(exactly: words[0]),
              let dispatchBound = UInt32(exactly: words[1]),
              words[2] <= 1
        else {
            preconditionFailure("Lean returned an invalid erased bridge cast plan")
        }
        return (
            TypeID(rawValue: Int32(bitPattern: target)),
            TypeID(rawValue: Int32(bitPattern: dispatchBound)),
            words[2] == 1
        )
    }

    static func erasedBridgeNeedsCast(dispatchIsSubtype: Bool) -> Bool {
        let decision = requireLeanResult(bindings?.scalars.erasedBridgeCastDecision.call(
            ErasedBridgeCastDecisionInput(dispatchIsSubtype: dispatchIsSubtype ? 1 : 0)
        ))
        precondition(decision.needsCast <= 1, "Lean returned an invalid erased bridge cast decision")
        return decision.needsCast == 1
    }
}
