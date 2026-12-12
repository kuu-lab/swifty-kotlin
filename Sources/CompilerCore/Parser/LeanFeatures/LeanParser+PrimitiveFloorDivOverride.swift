extension LeanParser {
    /// Encode one floorDiv extension candidate in the stable bit layout
    /// defined by PrimitiveFloorDivOverride.lean.
    static func primitiveFloorDivOverrideCandidateWord(
        symbolFound: Bool,
        accessible: Bool,
        callShapeMatches: Bool,
        originKnown: Bool,
        originIsUser: Bool,
        fqNameFirstIsKotlin: Bool
    ) -> UInt64 {
        var word: UInt64 = 0
        if symbolFound { word |= 1 }
        if accessible { word |= 2 }
        if callShapeMatches { word |= 4 }
        if originKnown { word |= 8 }
        if originIsUser { word |= 16 }
        if fqNameFirstIsKotlin { word |= 32 }
        return word
    }

    static func primitiveFloorDivHasUserExtension(
        receiverIsPrimitive: Bool,
        candidateWords: [UInt64]
    ) -> Bool? {
        guard let result = runScan(PrimitiveFloorDivOverrideInput(
            candidates: candidateWords,
            receiverIsPrimitive: receiverIsPrimitive
        ), capacityBoost: 1) else {
            return nil
        }
        return result.hasUserExtension
    }
}
