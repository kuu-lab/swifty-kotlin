import Foundation
@testable import CompilerCore
import Testing

@Suite("Signature class references planner")
struct SignatureClassRefsPlannerTests {
    @Test
    func preservesNestedClassReferencesInLongSignatures() {
        let outer = String(repeating: "A", count: 2050)
        let signature = "L\(outer)<LB<TT;>.C;>;"
        #expect(LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: signature) == [outer, "B", "B$C"])
    }

    @Test
    func retriesWhenNestedNamesExpandBeyondTheInputCapacity() {
        let outer = String(repeating: "A", count: 100)
        let signature = "L\(outer)<TT;>.C;"
        #expect(LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: signature) == [outer, "\(outer)$C"])
    }

    @Test("deeply nested generic signatures fit the planned Lean output capacity")
    func deeplyNestedGenericSignaturesFitCapacity() {
        let signature = "LA<LB<LC<TT;>.D;>.E;>;"
        #expect(LeanSignatureClassRefsPlanner.classReferences(in: signature) != nil)
    }

    @Test("type variable names are never reported as class references")
    func typeVariablesExcluded() {
        let refs = LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: "Ljava/util/List<TT;>;")
        #expect(!refs.contains("T"))
        #expect(refs.contains("java/util/List"))
    }

    @Test("dots in nested names become dollar signs")
    func nestedNamesMapped() {
        let refs = LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: "Lcom/foo/Outer.Inner;")
        #expect(refs.contains("com/foo/Outer$Inner"))
    }
}

@Suite("Signature variance planner")
struct SignatureVariancePlannerTests {
    @Test("nonredundant use-site variance always wins over declaration variance")
    func useSiteWins() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 1, declVariance: 2, parameterPosition: true, suppressed: false) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 2, declVariance: 1, parameterPosition: true, suppressed: false) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 3, declVariance: 2, parameterPosition: true, suppressed: false) == "*")
    }

    @Test("invariant arguments use declaration variance only in parameter position for nonfinal types")
    func declarationVarianceGating() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: false) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 1, parameterPosition: true, suppressed: false) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: false, suppressed: false) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 0, parameterPosition: true, suppressed: false) == "")
    }

    @Test("final argument types suppress automatic covariant wildcards")
    func finalArgumentSuppressesAutomaticWildcard() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: false, argumentFinal: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 1, parameterPosition: true, suppressed: false, argumentFinal: true) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 2, declVariance: 2, parameterPosition: true, suppressed: false, argumentFinal: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 1, declVariance: 1, parameterPosition: true, suppressed: false, argumentFinal: true) == "-")
    }

    @Test("forced wildcard ignores position and finality only when declaration variance exists")
    func forcedWildcardContract() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: false, suppressed: false, argumentFinal: true, forcedWildcard: true) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 1, parameterPosition: false, suppressed: false, argumentFinal: true, forcedWildcard: true) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 0, parameterPosition: true, suppressed: false, argumentFinal: true, forcedWildcard: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: true, argumentFinal: false, forcedWildcard: true) == "")
    }
}

@Suite
struct WindowedTransformBridgePlannerTests {
    @Test
    func choosesTheRightmostCallableAndPreservesExplicitArguments() {
        #expect(LeanWindowedTransformBridgePlanner.decision(
            callableFlags: [false, true, false, true, false]
        ) == .accepted(.init(
            callableIndex: 3,
            stepArgumentIndex: 1,
            partialWindowsArgumentIndex: 2,
            closureArgumentIndex: 4
        )))
    }

    @Test
    func defaultsOmittedStepAndPartialWindowsWithoutAClosureArgument() {
        #expect(LeanWindowedTransformBridgePlanner.decision(
            callableFlags: [false, true]
        ) == .accepted(.init(
            callableIndex: 1,
            stepArgumentIndex: nil,
            partialWindowsArgumentIndex: nil,
            closureArgumentIndex: nil
        )))
    }

    @Test
    func keepsExplicitStepAndDefaultsPartialWindows() {
        #expect(LeanWindowedTransformBridgePlanner.decision(
            callableFlags: [false, false, true]
        ) == .accepted(.init(
            callableIndex: 2,
            stepArgumentIndex: 1,
            partialWindowsArgumentIndex: nil,
            closureArgumentIndex: nil
        )))
    }

    @Test(arguments: [
        [false, false],
        [true, false],
        [false, false, false, false, true],
    ])
    func rejectsCallsWithoutASupportedCallablePosition(_ callableFlags: [Bool]) {
        #expect(LeanWindowedTransformBridgePlanner.decision(callableFlags: callableFlags) == .rejected)
    }
}

@Suite
struct FlatStringReturnPlannerBindingTests {
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = FlatStringReturnScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(FlatStringReturnScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }
}
