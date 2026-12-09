enum DefinitelyNullReceiverNullnessAction: UInt64 {
    case none = 0
    case queryDeclaredType = 1
}

enum DefinitelyNullReceiverPreLookupAction: UInt64 {
    case none = 0
    case lookupDeclaredMembers = 1
}

enum DefinitelyNullReceiverCandidateAction: UInt64 {
    case none = 0
    case resolveAccessible = 1
    case inaccessiblePrivate = 2
}

enum DefinitelyNullReceiverResolverOutcomeDecision: UInt64 {
    case none = 0
    case unsafeCall = 1
}

struct DefinitelyNullReceiverCandidateFact: Equatable {
    let hasSymbol: Bool
    let accessible: Bool
    let isPrivate: Bool
}

struct DefinitelyNullReceiverCandidateSelectionPlan: Equatable {
    let action: DefinitelyNullReceiverCandidateAction
    let inaccessiblePrivateIndex: Int?
    let accessibleIndexes: [Int]
}

extension LeanParser {
    static func definitelyNullReceiverNullnessAction(
        safeCall: Bool,
        lookupReceiverIsNullableNothing: Bool
    ) -> DefinitelyNullReceiverNullnessAction {
        let input = DefinitelyNullReceiverNullnessGateInput(
            safeCall: safeCall,
            lookupReceiverIsNullableNothing: lookupReceiverIsNullableNothing
        )
        let rows = requireLeanResult(runWordBatch([input]))
        precondition(rows.count == 1, "Lean definitely-null receiver nullness gate dropped its single row")
        return requireLeanResult(DefinitelyNullReceiverNullnessAction(rawValue: rows[0].action))
    }

    static func definitelyNullReceiverPreLookupAction(
        hasDeclaredType: Bool
    ) -> DefinitelyNullReceiverPreLookupAction {
        let input = DefinitelyNullReceiverPreLookupInput(hasDeclaredType: hasDeclaredType)
        let rows = requireLeanResult(runWordBatch([input]))
        precondition(rows.count == 1, "Lean definitely-null receiver pre-lookup dropped its single row")
        return requireLeanResult(DefinitelyNullReceiverPreLookupAction(rawValue: rows[0].action))
    }

    static func definitelyNullReceiverCandidateSelection(
        facts: [DefinitelyNullReceiverCandidateFact]
    ) -> DefinitelyNullReceiverCandidateSelectionPlan {
        var words = [UInt64(facts.count)]
        for fact in facts {
            words.append(fact.hasSymbol ? 1 : 0)
            words.append(fact.accessible ? 1 : 0)
            words.append(fact.isPrivate ? 1 : 0)
        }
        let result = requireLeanResult(runScan(DefinitelyNullReceiverCandidateSelectionInput(words: words)))
        precondition(result.valid, "Lean definitely-null receiver candidate selection rejected a well-formed input")
        let action = requireLeanResult(DefinitelyNullReceiverCandidateAction(rawValue: result.action))
        let accessibleIndexes = result.accessibleIndexes.map { word in
            guard let index = Int(exactly: word), index < facts.count else {
                preconditionFailure("Lean definitely-null receiver candidate selection returned an out-of-range accessible index")
            }
            return index
        }
        let inaccessiblePrivateIndex: Int?
        if result.inaccessiblePrivateIndexPlusOne == 0 {
            inaccessiblePrivateIndex = nil
        } else {
            guard let plusOne = Int(exactly: result.inaccessiblePrivateIndexPlusOne),
                  plusOne > 0, plusOne <= facts.count
            else {
                preconditionFailure("Lean definitely-null receiver candidate selection returned an out-of-range private index")
            }
            inaccessiblePrivateIndex = plusOne - 1
        }
        return DefinitelyNullReceiverCandidateSelectionPlan(
            action: action,
            inaccessiblePrivateIndex: inaccessiblePrivateIndex,
            accessibleIndexes: accessibleIndexes
        )
    }

    static func definitelyNullReceiverResolverOutcome(
        chosenCallee: Bool,
        ambiguousOverloadDiagnostic: Bool
    ) -> DefinitelyNullReceiverResolverOutcomeDecision {
        let input = DefinitelyNullReceiverResolverOutcomeInput(
            chosenCallee: chosenCallee,
            ambiguousOverloadDiagnostic: ambiguousOverloadDiagnostic
        )
        let rows = requireLeanResult(runWordBatch([input]))
        precondition(rows.count == 1, "Lean definitely-null receiver resolver outcome dropped its single row")
        return requireLeanResult(DefinitelyNullReceiverResolverOutcomeDecision(rawValue: rows[0].outcome))
    }
}
