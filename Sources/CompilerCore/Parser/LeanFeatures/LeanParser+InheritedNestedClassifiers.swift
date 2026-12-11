import Foundation

/// Typed bridge for the per-tier step of the inherited nested classifier
/// walk. The transport layout is documented in
/// `Sources/LeanParser/ParserProofs/Runtime/InheritedNestedClassifiers.lean`;
/// the kind and visibility codes mirror the constants in
/// `ParserProofs/InheritedNestedClassifiers.lean`.
///
/// Symbols travel as sign-extended raw values so every legal `SymbolID` —
/// including the negative raw values of synthetic symbols — round-trips
/// bit-exactly through the word transport.
struct InheritedNestedClassifierCandidateFacts: Equatable {
    let symbol: UInt64
    let kind: UInt64
    let parent: UInt64?
    let isExpect: Bool
    let hasActual: Bool
    let visibility: UInt64
    let externallyAccessible: Bool
}

struct InheritedNestedClassifierOwnerFacts {
    let symbol: UInt64
    let supers: [(symbol: UInt64, kind: UInt64)]
    let candidates: [InheritedNestedClassifierCandidateFacts]
}

struct InheritedNestedClassifierTierOutcome: Equatable {
    let found: [UInt64]
    let nextOwners: [UInt64]
    let visited: [UInt64]
}

extension LeanParser {
    /// Runs one tier of the walk. A bridge failure here is never a input-dependent
    /// condition — the output is bounded by the input word count and the host
    /// encodes the input itself — so it is a hard invariant violation, exactly
    /// like the other fully migrated production bridges.
    static func inheritedNestedClassifierTier(
        visited: [UInt64],
        owners: [InheritedNestedClassifierOwnerFacts]
    ) -> InheritedNestedClassifierTierOutcome {
        var tokens: [UInt64] = [UInt64(visited.count)]
        tokens.append(contentsOf: visited)
        tokens.append(UInt64(owners.count))
        for owner in owners {
            tokens.append(owner.symbol)
            tokens.append(UInt64(owner.supers.count))
            for supertype in owner.supers {
                tokens.append(supertype.symbol)
                tokens.append(supertype.kind)
            }
            tokens.append(UInt64(owner.candidates.count))
            for candidate in owner.candidates {
                tokens.append(candidate.symbol)
                tokens.append(candidate.kind)
                tokens.append(candidate.parent == nil ? 0 : 1)
                tokens.append(candidate.parent ?? 0)
                tokens.append(candidate.isExpect ? 1 : 0)
                tokens.append(candidate.hasActual ? 1 : 0)
                tokens.append(candidate.visibility)
                tokens.append(candidate.externallyAccessible ? 1 : 0)
            }
        }
        guard let result = runScan(InheritedNestedClassifiersInput(tokens: tokens)) else {
            preconditionFailure("Lean inherited nested classifier tier scan is unavailable")
        }
        guard result.valid == 1 else {
            preconditionFailure("Lean inherited nested classifier tier scan rejected the encoded input")
        }
        guard let outcome = decodeInheritedNestedClassifierTier(result.words) else {
            preconditionFailure("Lean inherited nested classifier tier scan returned a malformed outcome")
        }
        return outcome
    }

    private static func decodeInheritedNestedClassifierTier(_ words: [UInt64]) -> InheritedNestedClassifierTierOutcome? {
        func section(_ start: Int) -> (values: [UInt64], next: Int)? {
            guard start < words.count else { return nil }
            let count = Int(words[start])
            guard count >= 0, start + 1 + count <= words.count else { return nil }
            return (Array(words[(start + 1) ..< (start + 1 + count)]), start + 1 + count)
        }
        guard let found = section(0),
              let nextOwners = section(found.next),
              let visited = section(nextOwners.next),
              visited.next == words.count
        else {
            return nil
        }
        return InheritedNestedClassifierTierOutcome(
            found: found.values,
            nextOwners: nextOwners.values,
            visited: visited.values
        )
    }
}
