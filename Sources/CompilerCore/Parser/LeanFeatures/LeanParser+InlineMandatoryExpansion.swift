import Foundation

extension LeanParser {
    static func inlineMandatoryExpansion(
        hasKnownSymbol: Bool,
        knownSymbolIsBodyless: Bool,
        declaredNameExists: Bool,
        declaredNameMatches: Bool,
        externalNameMatches: Bool,
        candidateCount: Int,
        uniqueCandidateIsBodyless: Bool
    ) -> Bool? {
        guard candidateCount >= 0 else { return nil }
        guard let result = runWordBatch([InlineMandatoryExpansionInput(
            hasKnown: hasKnownSymbol ? 1 : 0,
            knownBodyless: knownSymbolIsBodyless ? 1 : 0,
            declaredExists: declaredNameExists ? 1 : 0,
            declaredMatches: declaredNameMatches ? 1 : 0,
            externalMatches: externalNameMatches ? 1 : 0,
            candidateCount: UInt64(candidateCount),
            uniqueCandidateBodyless: uniqueCandidateIsBodyless ? 1 : 0
        )])?.first, result.valid != 0, result.result <= 1 else { return nil }
        return result.result == 1
    }
}
