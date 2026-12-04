import Foundation

extension LeanParser {
    private static let inlineMandatoryExpansionEntry = featureSymbol(
        "kswiftk_lean_parser_inline_mandatory_expansion", as: WordPlan.self
    )

    /// Runs the Lean mandatory-residue decision. String identity comparisons are
    /// supplied as booleans; candidateCount is the full same-name candidate count.
    static func inlineMandatoryExpansion(
        hasKnownSymbol: Bool,
        knownSymbolIsBodyless: Bool,
        declaredNameExists: Bool,
        declaredNameMatches: Bool,
        externalNameMatches: Bool,
        candidateCount: Int,
        uniqueCandidateIsBodyless: Bool
    ) -> Bool? {
        guard let entry = inlineMandatoryExpansionEntry, candidateCount >= 0 else { return nil }
        let input: [UInt64] = [
            hasKnownSymbol ? 1 : 0,
            knownSymbolIsBodyless ? 1 : 0,
            declaredNameExists ? 1 : 0,
            declaredNameMatches ? 1 : 0,
            externalNameMatches ? 1 : 0,
            UInt64(candidateCount),
            uniqueCandidateIsBodyless ? 1 : 0,
        ]
        var output: [UInt64] = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1, output[0] <= 1 else { return nil }
        return output[0] == 1
    }
}
