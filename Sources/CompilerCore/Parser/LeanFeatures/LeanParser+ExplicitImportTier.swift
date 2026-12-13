import Foundation

enum LeanExplicitImportTierPhase: UInt64 {
    case structural = 0
    case applicability = 1
    case finalSelection = 2
}

struct LeanExplicitImportTierImportFact: Equatable {
    let path: [UInt64]
    let aliasName: UInt64?
    let isWildcard: Bool
}

struct LeanExplicitImportTierCandidateFact: Equatable {
    let fqName: [UInt64]
    let isTopLevelNonExtensionFunction: Bool
    var functionalLiteralFit: Bool
    var probeViable: Bool
}

struct LeanExplicitImportTierFacts: Equatable {
    let packagePath: [UInt64]
    let calleeName: UInt64?
    let hasApplicableImplicitMembers: Bool
    let hasFunctionalLiteralArgs: Bool
    let imports: [LeanExplicitImportTierImportFact]
    var candidates: [LeanExplicitImportTierCandidateFact]
}

enum LeanExplicitImportTierSelection: Equatable {
    case fallback
    case candidates([Int])
}

extension LeanParser {
    private static func appendExplicitImportTierPath(_ path: [UInt64], to words: inout [UInt64]) {
        words.append(UInt64(path.count))
        words.append(contentsOf: path)
    }

    static func encodeExplicitImportTierFacts(_ facts: LeanExplicitImportTierFacts) -> [UInt64] {
        var flags: UInt64 = 0
        if facts.calleeName != nil { flags |= 1 }
        if facts.hasApplicableImplicitMembers { flags |= 2 }
        if facts.hasFunctionalLiteralArgs { flags |= 4 }

        var words: [UInt64] = [1, flags, facts.calleeName ?? 0]
        appendExplicitImportTierPath(facts.packagePath, to: &words)
        words.append(UInt64(facts.imports.count))
        for importFact in facts.imports {
            var importFlags: UInt64 = 0
            if importFact.isWildcard { importFlags |= 1 }
            if importFact.aliasName != nil { importFlags |= 2 }
            words.append(importFlags)
            words.append(importFact.aliasName ?? 0)
            appendExplicitImportTierPath(importFact.path, to: &words)
        }
        words.append(UInt64(facts.candidates.count))
        for candidate in facts.candidates {
            var candidateFlags: UInt64 = 0
            if candidate.isTopLevelNonExtensionFunction { candidateFlags |= 1 }
            if candidate.functionalLiteralFit { candidateFlags |= 2 }
            if candidate.probeViable { candidateFlags |= 4 }
            words.append(candidateFlags)
            appendExplicitImportTierPath(candidate.fqName, to: &words)
        }
        return words
    }

    /// Runs one phase of the pure Lean explicit-import tier selection. A nil
    /// result means the typed bridge or its output contract is unavailable;
    /// `.fallback` is a valid Lean decision to keep the ordinary overload set.
    static func explicitImportTierSelection(
        facts: LeanExplicitImportTierFacts,
        phase: LeanExplicitImportTierPhase
    ) -> LeanExplicitImportTierSelection? {
        guard let result = runScan(
            ExplicitImportTierInput(
                words: encodeExplicitImportTierFacts(facts),
                phase: phase.rawValue
            ),
            capacityBoost: facts.candidates.count + 2
        ), let status = result.words.first else { return nil }

        switch status {
        case 0:
            guard result.words.count == 1 else { return nil }
            return .fallback
        case 1:
            let words = result.words.dropFirst()
            guard !words.isEmpty else { return nil }
            var indices: [Int] = []
            indices.reserveCapacity(words.count)
            var previous = -1
            for word in words {
                guard word <= UInt64(Int.max) else { return nil }
                let index = Int(word)
                guard index > previous, index < facts.candidates.count else { return nil }
                indices.append(index)
                previous = index
            }
            return .candidates(indices)
        default:
            return nil
        }
    }
}
