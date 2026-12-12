import Foundation

enum LeanFlowHandleConsumePlanner {
    struct Decision: Equatable {
        let retainForConsume: Bool
        let updatedRemainingConsumes: Int?
        let releaseAfterConsume: Bool
    }

    static func decision(
        isSymbolBacked: Bool,
        remainingConsumes: Int?,
        isLiveAfter: Bool
    ) -> Decision? {
        let count = max(0, remainingConsumes ?? 0)
        guard let encodedCount = UInt64(exactly: count),
              let result = LeanParser.runWordBatch([FlowHandleConsumePlanInput(
                isSymbolBacked: isSymbolBacked ? 1 : 0,
                hasRemainingConsumes: remainingConsumes == nil ? 0 : 1,
                remainingConsumes: encodedCount,
                isLiveAfter: isLiveAfter ? 1 : 0
              )])?.first,
              result.valid == 1,
              result.retainForConsume <= 1,
              result.updatesRemainingConsumes <= 1,
              result.releaseAfterConsume <= 1
        else {
            return nil
        }

        let updatedRemainingConsumes = result.updatesRemainingConsumes == 1
            ? Int(exactly: result.remainingConsumes)
            : nil
        guard result.updatesRemainingConsumes == 0 || updatedRemainingConsumes != nil else { return nil }
        return Decision(
            retainForConsume: result.retainForConsume == 1,
            updatedRemainingConsumes: updatedRemainingConsumes,
            releaseAfterConsume: result.releaseAfterConsume == 1
        )
    }

    static func authoritativeDecision(
        isSymbolBacked: Bool,
        remainingConsumes: Int?,
        isLiveAfter: Bool
    ) -> Decision {
        requireLeanResult(decision(
            isSymbolBacked: isSymbolBacked,
            remainingConsumes: remainingConsumes,
            isLiveAfter: isLiveAfter
        ))
    }
}
