/// Typed Swift facade for the Lean contextual compound-assignment planner.
/// Sema supplies oracle facts; Lean owns the gate, convergence, and diagnostic
/// restoration decisions.
enum LeanCompoundContextualArgumentPlanner {
    enum ProjectionKind: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
    }

    struct ProjectionFact: Equatable {
        let original: ProjectionKind
        let expected: ProjectionKind
        let payloadContainsNothing: Bool
        let projectionsEqual: Bool
    }

    struct CandidateFacts: Equatable {
        let hasUnarySignature: Bool
        let hasParameterType: Bool
        let typeVariableFree: Bool
        let hasConcreteExpectedType: Bool
        let hasClassTypePair: Bool
        let expectedType: TypeID?
        let projections: [ProjectionFact]
    }

    struct ExpectedPlan: Equatable {
        let hasUniqueExpected: Bool
        let expectedType: TypeID?
    }

    static func gate(
        isInferableNestedCall: Bool,
        originalIsError: Bool,
        originalContainsNothing: Bool,
        hasCandidates: Bool,
        originalResolutionClean: Bool
    ) -> LeanParser.CompoundContextualGateDecision {
        requireLeanResult(LeanParser.compoundContextualGate(
            isInferableNestedCall: isInferableNestedCall,
            originalIsError: originalIsError,
            originalContainsNothing: originalContainsNothing,
            hasCandidates: hasCandidates,
            originalResolutionClean: originalResolutionClean
        ))
    }

    /// Expected-plan word layout: bit flags and candidate count, then one row
    /// per candidate. Row flags use bit0 unary signature, bit1 parameter type,
    /// bit2 type-variable freedom, bit3 concrete expected type, and bit4 class
    /// pair. Each zipped projection contributes kind, kind, Nothing oracle, and
    /// exact-equality oracle words.
    static func expectedPlan(
        originalIsError: Bool,
        candidates: [CandidateFacts]
    ) -> ExpectedPlan {
        var words: [UInt64] = [originalIsError ? 1 : 0, UInt64(candidates.count)]
        for candidate in candidates {
            var flags: UInt64 = 0
            if candidate.hasUnarySignature { flags |= 1 }
            if candidate.hasParameterType { flags |= 2 }
            if candidate.typeVariableFree { flags |= 4 }
            if candidate.hasConcreteExpectedType { flags |= 8 }
            if candidate.hasClassTypePair { flags |= 16 }
            words.append(flags)
            words.append(encodedTypeID(candidate.expectedType))
            words.append(UInt64(candidate.projections.count))
            for projection in candidate.projections {
                words.append(projection.original.rawValue)
                words.append(projection.expected.rawValue)
                words.append(projection.payloadContainsNothing ? 1 : 0)
                words.append(projection.projectionsEqual ? 1 : 0)
            }
        }
        let result = requireLeanResult(LeanParser.compoundContextualExpectedPlan(words: words))
        return ExpectedPlan(hasUniqueExpected: result.hasUniqueExpected, expectedType: result.expectedType)
    }

    static func shouldRestoreDiagnostics(
        retryEmittedError: Bool,
        recoveredIsError: Bool,
        recoveredContainsError: Bool,
        hasRemovedDiagnostics: Bool
    ) -> Bool {
        requireLeanResult(LeanParser.compoundContextualDiagnosticRestore(
            retryEmittedError: retryEmittedError,
            recoveredIsError: recoveredIsError,
            recoveredContainsError: recoveredContainsError,
            hasRemovedDiagnostics: hasRemovedDiagnostics
        ))
    }

    private static func encodedTypeID(_ type: TypeID?) -> UInt64 {
        guard let type, type.rawValue >= 0 else { return 0 }
        return UInt64(UInt32(bitPattern: type.rawValue))
    }
}
