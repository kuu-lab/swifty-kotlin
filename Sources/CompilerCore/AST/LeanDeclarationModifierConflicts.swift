enum LeanDeclarationModifierConflicts {
    enum Kind {
        case member
        case classDecl
    }

    private static let spellings: [Int32: String] = [
        Modifiers.private.rawValue: "private",
        Modifiers.final.rawValue: "final",
        Modifiers.open.rawValue: "open",
        Modifiers.abstract.rawValue: "abstract",
        Modifiers.sealed.rawValue: "sealed",
        Modifiers.data.rawValue: "data",
        Modifiers.inline.rawValue: "inline",
        Modifiers.expect.rawValue: "expect",
        Modifiers.actual.rawValue: "actual",
        Modifiers.value.rawValue: "value",
        Modifiers.inner.rawValue: "inner",
        Modifiers.override.rawValue: "override",
    ]

    private static let conflictMask = spellings.keys.reduce(0, |)

    static func plan(
        _ modifiers: Modifiers,
        kind: Kind,
        invalidModifiers: Modifiers
    ) -> (emissions: [(String, String)], covered: Modifiers) {
        let present = modifiers.rawValue & conflictMask
        guard present.nonzeroBitCount >= 2 else { return ([], []) }
        let request = DeclarationModifierConflictsInput(
            isClass: kind == .classDecl,
            present: UInt32(bitPattern: present),
            invalid: UInt32(bitPattern: invalidModifiers.rawValue)
        )
        guard let result = LeanParser.runScan(request, capacityBoost: present.nonzeroBitCount) else {
            preconditionFailure("Lean declaration modifier conflicts are unavailable")
        }
        let emissions = result.emissions.map { word in
            let modifier = Int32(truncatingIfNeeded: word)
            let partner = Int32(truncatingIfNeeded: word >> 32)
            guard let name = spellings[modifier], let partnerName = spellings[partner] else {
                preconditionFailure("Invalid declaration conflict modifier returned by Lean")
            }
            return (name, partnerName)
        }
        return (emissions, Modifiers(rawValue: Int32(bitPattern: result.covered)))
    }
}
