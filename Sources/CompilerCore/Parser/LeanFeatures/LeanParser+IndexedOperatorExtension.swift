extension LeanParser {
    enum IndexedExtensionTier: Int {
        case local = 0, member, scoped, synthetic, bundled
    }

    enum IndexedExtensionMode: UInt8 {
        case tiers = 0, memberGroups, ordinaryCandidate, memberCandidate, syntheticCandidate
    }

    enum IndexedExtensionFact: Int {
        case isOperatorFunction = 0, hasMemberOwner, isSynthetic, isImported, hasPropertyParent
        case declaresReceiver, isHidden, isAccessible, isReplacedExpect, receiverMatches, isDslBlocked, isViable
    }

    private typealias IndexedExtensionQuery = @convention(c) (UnsafeRawPointer, Int) -> UInt8
    private typealias IndexedExtensionEntry = @convention(c) (
        UInt8, Int, UnsafeRawPointer, IndexedExtensionQuery
    ) -> UInt8

    private static let indexedExtensionEntry = featureSymbol(
        "kswiftk_lean_parser_indexed_operator_extension", as: IndexedExtensionEntry.self
    )

    static func indexedOperatorExtension(
        _ mode: IndexedExtensionMode,
        argument: Int = 0,
        diagnostics: DiagnosticEngine,
        range: SourceRange?,
        query: (Int) -> Bool
    ) -> Bool {
        guard let entry = indexedExtensionEntry else {
            reportUnavailable(diagnostics, at: range)
            return false
        }
        let result = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { state in
                entry(mode.rawValue, argument, state) { state, index in
                    let query = state.assumingMemoryBound(to: ((Int) -> Bool).self).pointee
                    return query(index) ? 1 : 0
                }
            }
        }
        if result > 1 {
            reportUnavailable(diagnostics, at: range)
        }
        return result == 1
    }
}
