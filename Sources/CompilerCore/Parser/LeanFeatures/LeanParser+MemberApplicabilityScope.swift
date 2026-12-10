import Foundation

/// Transport facts for one member-applicability candidate. Symbol words are
/// sign-extended raw symbol IDs so synthetic negative IDs round-trip exactly.
/// `receiverMask` is a little-endian 64-bit bitset over implicit-receiver
/// tower entries.
struct MemberApplicabilityScopeCandidateFacts: Equatable {
    let symbol: UInt64
    let regularNominal: Bool
    let scopeExtension: Bool
    let dslBlocked: Bool
    let visible: Bool
    let admissible: Bool
    let receiverMask: [UInt64]
}

enum MemberApplicabilityScopeVerdict: UInt64 {
    case applicable = 0
    case inapplicable = 1
    case deferred = 2
}

enum MemberApplicabilityScopeAction: UInt64 {
    case final = 0
    case probe = 1
    case retryNeeded = 2
}

struct MemberApplicabilityScopePlan: Equatable {
    let action: MemberApplicabilityScopeAction
    let receiver: Int
    let probe: [UInt64]
    let final: [UInt64]
    let excluded: [UInt64]
    let known: [UInt64]
}

extension LeanParser {
    private static let memberApplicabilityFlagRegular: UInt64 = 1
    private static let memberApplicabilityFlagScopeExtension: UInt64 = 2
    private static let memberApplicabilityFlagDslBlocked: UInt64 = 4
    private static let memberApplicabilityFlagVisible: UInt64 = 8
    private static let memberApplicabilityFlagAdmissible: UInt64 = 16

    private static func appendMemberApplicabilityCandidate(
        _ candidate: MemberApplicabilityScopeCandidateFacts,
        maskWidth: Int,
        to tokens: inout [UInt64]
    ) {
        var flags: UInt64 = 0
        if candidate.regularNominal { flags |= memberApplicabilityFlagRegular }
        if candidate.scopeExtension { flags |= memberApplicabilityFlagScopeExtension }
        if candidate.dslBlocked { flags |= memberApplicabilityFlagDslBlocked }
        if candidate.visible { flags |= memberApplicabilityFlagVisible }
        if candidate.admissible { flags |= memberApplicabilityFlagAdmissible }
        tokens.append(candidate.symbol)
        tokens.append(flags)
        for index in 0 ..< maskWidth {
            tokens.append(index < candidate.receiverMask.count ? candidate.receiverMask[index] : 0)
        }
    }

    private static func appendMemberApplicabilityCandidates(
        _ candidates: [MemberApplicabilityScopeCandidateFacts],
        maskWidth: Int,
        to tokens: inout [UInt64]
    ) {
        tokens.append(UInt64(candidates.count))
        for candidate in candidates {
            appendMemberApplicabilityCandidate(candidate, maskWidth: maskWidth, to: &tokens)
        }
    }

    private static func appendMemberApplicabilitySymbols(_ symbols: [UInt64], to tokens: inout [UInt64]) {
        tokens.append(UInt64(symbols.count))
        tokens.append(contentsOf: symbols)
    }

    private static func runMemberApplicabilityScope(_ tokens: [UInt64]) -> [UInt64] {
        guard let result = runScan(
            MemberApplicabilityScopeInput(tokens: tokens),
            capacityBoost: tokens.count + 16
        ), result.valid == 1 else {
            preconditionFailure("Lean member-applicability scope selection is unavailable")
        }
        return result.words
    }

    private static func memberApplicabilitySection(
        _ words: [UInt64],
        at start: Int
    ) -> (values: [UInt64], next: Int)? {
        guard start < words.count, words[start] <= UInt64(Int.max) else { return nil }
        let count = Int(words[start])
        guard count >= 0, start + 1 + count <= words.count else { return nil }
        return (Array(words[(start + 1) ..< (start + 1 + count)]), start + 1 + count)
    }

    private static func decodeMemberApplicabilityPlan(_ words: [UInt64]) -> MemberApplicabilityScopePlan? {
        guard words.count >= 2,
              let action = MemberApplicabilityScopeAction(rawValue: words[0]),
              words[1] <= UInt64(Int.max),
              let probe = memberApplicabilitySection(words, at: 2),
              let final = memberApplicabilitySection(words, at: probe.next),
              let excluded = memberApplicabilitySection(words, at: final.next),
              let known = memberApplicabilitySection(words, at: excluded.next),
              known.next == words.count
        else { return nil }
        return MemberApplicabilityScopePlan(
            action: action,
            receiver: Int(words[1]),
            probe: probe.values,
            final: final.values,
            excluded: excluded.values,
            known: known.values
        )
    }

    private static func memberApplicabilityPlan(_ tokens: [UInt64]) -> MemberApplicabilityScopePlan {
        guard let plan = decodeMemberApplicabilityPlan(runMemberApplicabilityScope(tokens)) else {
            preconditionFailure("Lean member-applicability scope selection returned a malformed plan")
        }
        return plan
    }

    static func memberApplicabilityScopeSeed(
        receiverCount: Int,
        original: [MemberApplicabilityScopeCandidateFacts],
        initialMembers: [MemberApplicabilityScopeCandidateFacts]
    ) -> MemberApplicabilityScopePlan {
        let maskWidth = (receiverCount + 63) / 64
        var tokens: [UInt64] = [0, UInt64(receiverCount)]
        appendMemberApplicabilityCandidates(original, maskWidth: maskWidth, to: &tokens)
        appendMemberApplicabilityCandidates(initialMembers, maskWidth: maskWidth, to: &tokens)
        return memberApplicabilityPlan(tokens)
    }

    static func memberApplicabilityScopeAfterProbe(
        verdict: MemberApplicabilityScopeVerdict,
        original: [UInt64],
        current: [UInt64],
        excluded: [UInt64]
    ) -> MemberApplicabilityScopePlan {
        var tokens: [UInt64] = [1, verdict.rawValue]
        appendMemberApplicabilitySymbols(original, to: &tokens)
        appendMemberApplicabilitySymbols(current, to: &tokens)
        appendMemberApplicabilitySymbols(excluded, to: &tokens)
        return memberApplicabilityPlan(tokens)
    }

    static func memberApplicabilityScopeRetry(
        receiverCount: Int,
        next: [MemberApplicabilityScopeCandidateFacts],
        excluded: [UInt64]
    ) -> MemberApplicabilityScopePlan {
        let maskWidth = (receiverCount + 63) / 64
        var tokens: [UInt64] = [2, UInt64(receiverCount)]
        appendMemberApplicabilityCandidates(next, maskWidth: maskWidth, to: &tokens)
        appendMemberApplicabilitySymbols(excluded, to: &tokens)
        return memberApplicabilityPlan(tokens)
    }

    static func memberApplicabilityScopeAdmission(
        excluded: Bool,
        kind: UInt64,
        dslBlocked: Bool,
        accessible: Bool
    ) -> Bool {
        let words = runMemberApplicabilityScope([
            3,
            excluded ? 1 : 0,
            kind,
            dslBlocked ? 1 : 0,
            accessible ? 1 : 0,
        ])
        guard words == [1] || words == [0] else {
            preconditionFailure("Lean member-applicability retry admission returned a malformed answer")
        }
        return words == [1]
    }
}
