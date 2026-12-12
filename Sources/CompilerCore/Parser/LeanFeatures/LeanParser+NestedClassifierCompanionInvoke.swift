struct LeanNestedClassifierCompanionInvokeVisibilityPlan: Equatable {
    let action: UInt64
    let firstInvisibleIndex: UInt64
    let visibleIndices: [UInt64]
    let invisibleIndices: [UInt64]
}

extension LeanParser {
    static let nestedClassifierCompanionInvokeActionProceed: UInt64 = 0
    static let nestedClassifierCompanionInvokeActionVisibilityError: UInt64 = 1
    static let nestedClassifierCompanionInvokeActionEmptyAfterVisibility: UInt64 = 2

    static let nestedClassifierCompanionInvokeStatusVisible: UInt64 = 0
    static let nestedClassifierCompanionInvokeStatusInvisible: UInt64 = 1
    static let nestedClassifierCompanionInvokeStatusDropped: UInt64 = 2

    private static func nestedClassifierCompanionInvoke(words: [UInt64]) -> [UInt64]? {
        runScan(NestedClassifierCompanionInvokeInput(words: words))?.words
    }

    static func nestedClassifierCompanionInvokeSlots(
        objectSelfPresent: Bool,
        companionBlockPresent: Bool,
        companionPresent: Bool
    ) -> [UInt64]? {
        nestedClassifierCompanionInvoke(words: [
            0,
            objectSelfPresent ? 1 : 0,
            companionBlockPresent ? 1 : 0,
            companionPresent ? 1 : 0,
        ])
    }

    static func nestedClassifierCompanionInvokeOperatorIndices(isOperator: [Bool]) -> [UInt64]? {
        var words: [UInt64] = [1, UInt64(isOperator.count)]
        words.append(contentsOf: isOperator.map { $0 ? 1 : 0 })
        return nestedClassifierCompanionInvoke(words: words)
    }

    static func nestedClassifierCompanionInvokeVisibilityPlan(
        statuses: [UInt64]
    ) -> LeanNestedClassifierCompanionInvokeVisibilityPlan? {
        var words: [UInt64] = [2, UInt64(statuses.count)]
        words.append(contentsOf: statuses)
        guard let output = nestedClassifierCompanionInvoke(words: words),
              output.count >= 4,
              let visibleCount = Int(exactly: output[2]),
              let invisibleCount = Int(exactly: output[3]),
              output.count == 4 + visibleCount + invisibleCount
        else {
            return nil
        }
        return LeanNestedClassifierCompanionInvokeVisibilityPlan(
            action: output[0],
            firstInvisibleIndex: output[1],
            visibleIndices: Array(output[4 ..< 4 + visibleCount]),
            invisibleIndices: Array(output[(4 + visibleCount) ..< output.count])
        )
    }
}
