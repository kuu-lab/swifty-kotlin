extension LeanParser {
    struct OrphanActualFacts: OptionSet {
        let rawValue: UInt8

        static let hasDeclarationSite = Self(rawValue: 1 << 0)
        static let bundledStdlib = Self(rawValue: 1 << 1)
        static let actualParent = Self(rawValue: 1 << 2)
        static let sameNameExpect = Self(rawValue: 1 << 3)
    }

    static func orphanActualDiagnosticIndices(_ facts: [OrphanActualFacts]) -> [Int] {
        guard let result = runScan(
            OrphanActualDiagnosticsInput(bytes: facts.map(\.rawValue)),
            capacityBoost: facts.count
        ), result.words.allSatisfy({ $0 < UInt64(facts.count) })
        else {
            preconditionFailure("Lean orphan actual diagnostic planning failed.")
        }
        return result.words.map(Int.init)
    }
}
