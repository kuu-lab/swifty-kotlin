import Foundation

enum LeanStaticMethodLookupTier: UInt64 {
    case qualified = 0
    case shortName = 1
}

enum LeanStaticMethodVisibilityOutcome: UInt64 {
    case elided = 0
    case visible = 1
    case invisible = 2
}

/// Transport facts for one raw lookup result. Swift hydrates only the facts
/// needed by the bridge; Lean composes them into the static-method predicate.
struct LeanStaticMethodCandidateFacts: Equatable {
    let symbolPresent: Bool
    let isFunction: Bool
    let parentPresent: Bool
    let parent: UInt64
    let hasSignature: Bool
    let receiverTypeAbsent: Bool
}

enum LeanStaticMethodCandidatePlan: Equatable {
    case candidates([Int])
    case shortNameFallback
    case noCandidates
}

enum LeanStaticMethodVisibilityPlan: Equatable {
    case fallThrough
    case diagnoseInvisible(Int)
    case resolveVisible([Int])
}

extension LeanParser {
    /// Sign-extended raw symbol transport. Equality is the only operation Lean
    /// performs on these words, so negative synthetic IDs round-trip exactly.
    static func staticMethodSymbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(bitPattern: Int64(symbol.rawValue))
    }

    private static func encodeStaticMethodCandidates(
        tier: LeanStaticMethodLookupTier,
        owner: UInt64,
        candidates: [LeanStaticMethodCandidateFacts]
    ) -> [UInt64] {
        var tokens: [UInt64] = [tier.rawValue, owner, UInt64(candidates.count)]
        for candidate in candidates {
            tokens.append(candidate.symbolPresent ? 1 : 0)
            tokens.append(candidate.isFunction ? 1 : 0)
            tokens.append(candidate.parentPresent ? 1 : 0)
            tokens.append(candidate.parent)
            tokens.append(candidate.hasSignature ? 1 : 0)
            tokens.append(candidate.receiverTypeAbsent ? 1 : 0)
        }
        return tokens
    }

    private static func decodeIncreasingIndices(
        _ words: ArraySlice<UInt64>, upperBound: Int
    ) -> [Int]? {
        var indices: [Int] = []
        indices.reserveCapacity(words.count)
        var previous = -1
        for word in words {
            guard word <= UInt64(Int.max) else { return nil }
            let index = Int(word)
            guard index > previous, index < upperBound else { return nil }
            indices.append(index)
            previous = index
        }
        return indices
    }

    private static func decodeStaticMethodCandidatePlan(
        _ words: [UInt64], tier: LeanStaticMethodLookupTier, candidateCount: Int
    ) -> LeanStaticMethodCandidatePlan? {
        guard let tag = words.first else { return nil }
        switch tag {
        case 1:
            guard words.count >= 2, words[1] <= UInt64(Int.max) else { return nil }
            let count = Int(words[1])
            guard count == words.count - 2 else { return nil }
            guard let indices = decodeIncreasingIndices(words.dropFirst(2), upperBound: candidateCount) else {
                return nil
            }
            return .candidates(indices)
        case 2:
            guard tier == .qualified, words.count == 1 else { return nil }
            return .shortNameFallback
        case 3:
            guard tier == .shortName, words.count == 1 else { return nil }
            return .noCandidates
        default:
            return nil
        }
    }

    /// Runs the static-method candidate and lookup-tier plan. Nil means the
    /// typed bridge or its output contract is unavailable; `.shortNameFallback`
    /// is a valid Lean decision and must trigger the legacy lazy lookup.
    static func staticMethodCandidatePlan(
        tier: LeanStaticMethodLookupTier,
        owner: UInt64,
        candidates: [LeanStaticMethodCandidateFacts]
    ) -> LeanStaticMethodCandidatePlan? {
        guard let result = runScan(
            StaticMethodTierInput(
                tokens: encodeStaticMethodCandidates(tier: tier, owner: owner, candidates: candidates),
                phase: 0
            ),
            capacityBoost: candidates.count + 4
        ), result.valid == 1 else { return nil }
        return decodeStaticMethodCandidatePlan(result.words, tier: tier, candidateCount: candidates.count)
    }

    private static func decodeStaticMethodVisibilityPlan(
        _ words: [UInt64], outcomeCount: Int
    ) -> LeanStaticMethodVisibilityPlan? {
        guard let tag = words.first else { return nil }
        switch tag {
        case 0:
            guard words.count == 1 else { return nil }
            return .fallThrough
        case 1:
            guard words.count == 2, words[1] <= UInt64(Int.max) else { return nil }
            let index = Int(words[1])
            guard index < outcomeCount else { return nil }
            return .diagnoseInvisible(index)
        case 2:
            guard words.count >= 2, words[1] <= UInt64(Int.max) else { return nil }
            let count = Int(words[1])
            guard count > 0, count == words.count - 2 else { return nil }
            guard let indices = decodeIncreasingIndices(words.dropFirst(2), upperBound: outcomeCount) else {
                return nil
            }
            return .resolveVisible(indices)
        default:
            return nil
        }
    }

    /// Runs the visibility ordering plan for one already selected static tier.
    /// The host visibility checker remains authoritative for accessibility;
    /// Lean orders the resulting visible, invisible, and elided facts.
    static func staticMethodVisibilityPlan(
        outcomes: [LeanStaticMethodVisibilityOutcome]
    ) -> LeanStaticMethodVisibilityPlan? {
        var tokens: [UInt64] = [UInt64(outcomes.count)]
        tokens.append(contentsOf: outcomes.map(\.rawValue))
        guard let result = runScan(
            StaticMethodTierInput(tokens: tokens, phase: 1),
            capacityBoost: outcomes.count + 4
        ), result.valid == 1 else { return nil }
        return decodeStaticMethodVisibilityPlan(result.words, outcomeCount: outcomes.count)
    }
}
