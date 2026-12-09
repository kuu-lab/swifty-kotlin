@testable import CompilerCore
import Testing

@Suite("Compound contextual argument Lean migration")
struct CompoundContextualArgumentPlannerTests {
    private typealias Planner = LeanCompoundContextualArgumentPlanner
    private typealias CandidateFacts = Planner.CandidateFacts
    private typealias ProjectionFact = Planner.ProjectionFact

    private func concreteCandidate(
        _ type: TypeID,
        projections: [ProjectionFact] = [],
        hasConcreteExpectedType: Bool = true,
        hasClassTypePair: Bool = true
    ) -> CandidateFacts {
        CandidateFacts(
            hasUnarySignature: true,
            hasParameterType: true,
            typeVariableFree: true,
            hasConcreteExpectedType: hasConcreteExpectedType,
            hasClassTypePair: hasClassTypePair,
            expectedType: type,
            projections: projections
        )
    }

    @Test("Retry gate requires an inferable Nothing/error value, candidates, and a failed original resolution")
    func retryGateConditions() {
        let retry = Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: true,
            originalResolutionClean: false
        )
        #expect(retry.eligible)
        #expect(retry.shouldRetry)

        #expect(!Planner.gate(
            isInferableNestedCall: false,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: true,
            originalResolutionClean: false
        ).shouldRetry)
        #expect(!Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: false,
            hasCandidates: true,
            originalResolutionClean: false
        ).shouldRetry)
        #expect(!Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: false,
            originalResolutionClean: false
        ).shouldRetry)
        #expect(!Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: true,
            originalResolutionClean: true
        ).shouldRetry)
        #expect(Planner.gate(
            isInferableNestedCall: true,
            originalIsError: true,
            originalContainsNothing: false,
            hasCandidates: true,
            originalResolutionClean: false
        ).shouldRetry)
    }

    @Test("Equal expected type IDs converge while distinct IDs remain ambiguous")
    func expectedTypeConvergence() {
        let first = TypeID(rawValue: 71)
        let second = TypeID(rawValue: 72)

        let converged = Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(first), concreteCandidate(first)]
        )
        #expect(converged.hasUniqueExpected)
        #expect(converged.expectedType == first)

        let ambiguous = Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(first), concreteCandidate(second)]
        )
        #expect(!ambiguous.hasUniqueExpected)
        #expect(ambiguous.expectedType == nil)
    }

    @Test("Nothing accepts non-star projection mismatch; equality and star rules stay structural")
    func projectionCompatibility() {
        let type = TypeID(rawValue: 73)
        let nothingMismatch = ProjectionFact(
            original: .invariant,
            expected: .out,
            payloadContainsNothing: true,
            projectionsEqual: false
        )
        #expect(Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [nothingMismatch])]
        ).expectedType == type)

        let plainMismatch = ProjectionFact(
            original: .invariant,
            expected: .out,
            payloadContainsNothing: false,
            projectionsEqual: false
        )
        #expect(!Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [plainMismatch])]
        ).hasUniqueExpected)

        let exactMismatchShape = ProjectionFact(
            original: .out,
            expected: .out,
            payloadContainsNothing: false,
            projectionsEqual: true
        )
        #expect(Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [exactMismatchShape])]
        ).expectedType == type)

        let starNothingMismatch = ProjectionFact(
            original: .star,
            expected: .invariant,
            payloadContainsNothing: true,
            projectionsEqual: false
        )
        #expect(!Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [starNothingMismatch])]
        ).hasUniqueExpected)
    }

    @Test("Error original types use the parameter type without concrete projection facts")
    func errorOriginalBypassesProjectionMatch() {
        let type = TypeID(rawValue: 74)
        let candidate = CandidateFacts(
            hasUnarySignature: true,
            hasParameterType: true,
            typeVariableFree: true,
            hasConcreteExpectedType: false,
            hasClassTypePair: false,
            expectedType: type,
            projections: []
        )
        let plan = Planner.expectedPlan(originalIsError: true, candidates: [candidate])
        #expect(plan.hasUniqueExpected)
        #expect(plan.expectedType == type)
    }

    @Test("Malformed generated scan input is rejected by the typed bridge")
    func malformedPlanInputIsRejected() {
        #expect(LeanParser.compoundContextualExpectedPlan(words: []) == nil)
        #expect(LeanParser.compoundContextualExpectedPlan(words: [0, 1, 0]) == nil)
    }

    @Test("Diagnostic restoration follows retry error, recovered error, and removed-diagnostic facts")
    func diagnosticRestoreConditions() {
        #expect(Planner.shouldRestoreDiagnostics(
            retryEmittedError: false,
            recoveredIsError: true,
            recoveredContainsError: false,
            hasRemovedDiagnostics: true
        ))
        #expect(Planner.shouldRestoreDiagnostics(
            retryEmittedError: false,
            recoveredIsError: false,
            recoveredContainsError: true,
            hasRemovedDiagnostics: true
        ))
        #expect(!Planner.shouldRestoreDiagnostics(
            retryEmittedError: true,
            recoveredIsError: true,
            recoveredContainsError: false,
            hasRemovedDiagnostics: true
        ))
        #expect(!Planner.shouldRestoreDiagnostics(
            retryEmittedError: false,
            recoveredIsError: false,
            recoveredContainsError: false,
            hasRemovedDiagnostics: true
        ))
        #expect(!Planner.shouldRestoreDiagnostics(
            retryEmittedError: false,
            recoveredIsError: true,
            recoveredContainsError: false,
            hasRemovedDiagnostics: false
        ))
    }
}
