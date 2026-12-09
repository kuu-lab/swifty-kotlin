extension LeanParser {
    private typealias CollectionLiteralOfInvalidSite = @convention(c) (UInt8) -> UInt8

    private static let collectionLiteralOfInvalidSiteEntry = featureSymbol(
        "kswiftk_lean_parser_collection_literal_of_invalid_site", as: CollectionLiteralOfInvalidSite.self
    )

    private static let collectionLiteralOfTargetsEntry = featureSymbol(
        "kswiftk_lean_parser_collection_literal_of_targets", as: WordPlan.self
    )

    static func collectionLiteralOfInvalidSite(isCompanionMember: Bool) -> Bool {
        guard let entry = collectionLiteralOfInvalidSiteEntry else {
            preconditionFailure("Missing Lean collection literal 'of' declaration check")
        }
        switch entry(isCompanionMember ? 1 : 0) {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean collection literal 'of' declaration check failed")
        }
    }

    static func collectionLiteralOfDiagnosticTargets(_ members: [FunDecl], interner: StringInterner) -> [Int] {
        guard !members.isEmpty else { return [] }
        guard let entry = collectionLiteralOfTargetsEntry else {
            preconditionFailure("Missing Lean collection literal 'of' overload check")
        }

        let input: [UInt64] = members.map { member in
            let hasOfName: UInt64 = interner.resolve(member.name) == "of" ? 1 : 0
            let hasOperator: UInt64 = member.modifiers.contains(.operator) ? 2 : 0
            let hasVararg: UInt64 = member.valueParams.contains(where: \.isVararg) ? 4 : 0
            return hasOfName | hasOperator | hasVararg
        }
        var output = [UInt64](repeating: 0, count: members.count)
        let written = input.withUnsafeBufferPointer { source in
            output.withUnsafeMutableBufferPointer { target in
                entry(source.baseAddress!, source.count, target.baseAddress!, target.count)
            }
        }
        precondition(written <= UInt64(members.count), "Lean collection literal 'of' overload check failed")
        return output.prefix(Int(written)).map { index in
            precondition(index < UInt64(members.count), "Invalid Lean collection literal 'of' diagnostic target")
            return Int(index)
        }
    }
}
