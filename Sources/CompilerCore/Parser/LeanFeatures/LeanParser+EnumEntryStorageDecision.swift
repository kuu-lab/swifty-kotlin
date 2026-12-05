enum EnumEntryStorageExpressionKind: UInt8 {
    case other = 0
    case literal = 1
    case unary = 2
}

extension LeanParser {
    static func enumEntryStorageDecision(
        hasVararg: Bool,
        hasMutableStoredProperty: Bool,
        hasNonPrimaryConstructorBinding: Bool,
        hasClassInitBlock: Bool,
        hasEntryInitBlock: Bool,
        hasEnumBodyStoredProperty: Bool,
        hasEntryBodyProperty: Bool,
        hasEntryBodyGetter: Bool,
        expressionShapes: [[EnumEntryStorageExpressionKind]]
    ) -> Bool? {
        var encodedShapes: [UInt8] = []
        for shape in expressionShapes {
            var length = UInt64(exactly: shape.count) ?? .max
            guard length != .max else { return nil }
            for _ in 0 ..< 8 {
                encodedShapes.append(UInt8(truncatingIfNeeded: length))
                length >>= 8
            }
            encodedShapes.append(contentsOf: shape.map(\.rawValue))
        }

        guard let expressionCount = UInt64(exactly: expressionShapes.count),
              let result = runScan(
                  EnumEntryStorageDecisionInput(
                      expressionShapes: encodedShapes,
                      hasVararg: hasVararg,
                      hasMutableStoredProperty: hasMutableStoredProperty,
                      hasNonPrimaryConstructorBinding: hasNonPrimaryConstructorBinding,
                      hasClassInitBlock: hasClassInitBlock,
                      hasEntryInitBlock: hasEntryInitBlock,
                      hasEnumBodyStoredProperty: hasEnumBodyStoredProperty,
                      hasEntryBodyProperty: hasEntryBodyProperty,
                      hasEntryBodyGetter: hasEntryBodyGetter,
                      expressionCount: expressionCount
                  )
              ), result.words.count == 1, result.words[0] <= 1
        else {
            return nil
        }
        return result.words[0] == 1
    }
}
