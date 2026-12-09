import Foundation

enum LeanFlowRewritePlanner {
    enum CalleeTag: UInt8, Hashable, Sendable {
        case other = 0
        case flowCreate = 1
        case flowEmit = 2
        case flowCollect = 3
        case flowCollectLatest = 4
        case flowToList = 5
        case flowFirst = 6
        case flowSingle = 7
    }

    struct Input: Sendable {
        let hasSymbol: Bool
        let symbolIsSynthetic: Bool
        let symbolIsSourceBacked: Bool
        let linkNameIsSourceBacked: Bool
        let calleeTag: CalleeTag
        let argumentCount: UInt8
        let hasIntegerRuntimeTag: Bool
        let runtimeTag: UInt8
    }

    struct Decision: Equatable, Sendable {
        let isRewriteCandidate: Bool
        let isTransformEmitCall: Bool
    }

    static func decision(_ input: Input) -> Decision? {
        guard let result = LeanParser.flowRewriteCandidateDecision(
            hasSymbol: input.hasSymbol ? 1 : 0,
            symbolIsSynthetic: input.symbolIsSynthetic ? 1 : 0,
            symbolIsSourceBacked: input.symbolIsSourceBacked ? 1 : 0,
            linkNameIsSourceBacked: input.linkNameIsSourceBacked ? 1 : 0,
            calleeTag: input.calleeTag.rawValue,
            argumentCount: input.argumentCount,
            hasIntegerRuntimeTag: input.hasIntegerRuntimeTag ? 1 : 0,
            runtimeTag: input.runtimeTag
        ) else {
            return nil
        }
        return Decision(
            isRewriteCandidate: result.isRewriteCandidate != 0,
            isTransformEmitCall: result.isTransformEmitCall != 0
        )
    }

    static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}
