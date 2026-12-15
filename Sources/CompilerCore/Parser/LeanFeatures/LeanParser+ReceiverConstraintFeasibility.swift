extension LeanParser {
    enum ReceiverComparison: UInt8 {
        case accept = 0
        case nominal = 1
        case structural = 2
    }

    static func mergeReceiverBounds(signature: [TypeID], symbol: [TypeID]) -> [TypeID] {
        let bounds = (signature + symbol).map { UInt64(UInt32(bitPattern: $0.rawValue)) }
        let result = requireLeanResult(runScan(ReceiverConstraintBoundsInput(
            bounds: bounds,
            signatureCount: UInt64(signature.count)
        )))
        return result.bounds.map { TypeID(rawValue: Int32(bitPattern: UInt32($0))) }
    }

    static func receiverComparison(
        unresolvedBound: Bool,
        actualHead: SymbolID?,
        targetHead: SymbolID?
    ) -> ReceiverComparison {
        let result = requireLeanResult(bindings?.scalars.receiverConstraintComparison.call(
            ReceiverConstraintComparisonInput(
                unresolvedBound: unresolvedBound ? 1 : 0,
                actualHead: actualHead.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max,
                targetHead: targetHead.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
            )
        ))
        return requireLeanResult(ReceiverComparison(rawValue: result.comparison))
    }
}
