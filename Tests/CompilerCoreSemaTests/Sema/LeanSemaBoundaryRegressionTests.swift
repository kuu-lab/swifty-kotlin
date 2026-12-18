@testable import CompilerCore
import Foundation
import Testing

extension OverrideDefaultProviderPlannerTests {
    @Test
    func batchRejectsMissingHeaderCells() {
        #expect(LeanParser.overrideDefaultProviderBatch([], outputCapacity: 0) == .failure(.inputOutOfBounds))
        #expect(LeanParser.overrideDefaultProviderBatch([0], outputCapacity: 0) == .failure(.inputOutOfBounds))
    }

    @Test
    func batchAcceptsAnEmptyGraphAndZeroOutputCapacity() {
        #expect(LeanParser.overrideDefaultProviderBatch([0, 0], outputCapacity: 0) == .success([]))
    }

    @Test(arguments: [UInt32(0), 2, UInt32.max])
    func batchRejectsUnknownVersions(version: UInt32) {
        #expect(LeanParser.overrideDefaultProviderBatch([], outputCapacity: 0, version: version) == .failure(.unsupportedVersion))
    }

    @Test
    func batchRejectsUndersizedOutput() {
        let twoRootsWithoutProviders: [UInt64] = [1, 2, 0, 0, 0, 0]
        for capacity in 0 ... 1 {
            #expect(LeanParser.overrideDefaultProviderBatch(twoRootsWithoutProviders, outputCapacity: capacity) == .failure(.outputTooSmall))
        }
    }

    @Test
    func batchDistinguishesNegativeResultsFromLeanFailures() {
        let validGraph: [UInt64] = [2, 2, 0, 1, 2, 1, 1, 1, 0]
        #expect(LeanParser.overrideDefaultProviderBatch(validGraph, outputCapacity: 3) == .success([1, UInt64.max]))

        let truncatedGraph: [UInt64] = Array(validGraph.dropLast())
        let rootOutOfBounds: [UInt64] = [1, 1, 1, 0, 0]
        let candidateOutOfBounds: [UInt64] = [1, 1, 0, 2, 1, UInt64.max]
        for invalidGraph in [truncatedGraph, rootOutOfBounds, candidateOutOfBounds, validGraph + [0]] {
            #expect(LeanParser.overrideDefaultProviderBatch(invalidGraph, outputCapacity: 2) == .failure(.leanFailure))
        }
    }
}

@Suite("Override default provider planner")
struct OverrideDefaultProviderPlannerTests {
    @Test("chain resolves to the nearest ancestor with a default")
    func chainResolution() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, false, true],
            isOverride: [true, true, false],
            candidates: [[1], [2], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [2])
    }

    @Test("first candidate in declaration order wins the diamond")
    func diamondPriority() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, true, true],
            isOverride: [true, false, false],
            candidates: [[1, 2], [], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [1])
    }

    @Test("cycles terminate without a provider")
    func cyclesTerminate() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, false],
            isOverride: [true, true],
            candidates: [[1], [0]]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [nil])
    }

    @Test("multiple roots map back to their own providers")
    func multipleRootsIndependentProviders() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, false, true, false, true],
            isOverride: [true, true, false, true, false],
            candidates: [[1], [2], [], [4], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0, 3, 1]) == [2, 4, 2])
    }

    @Test("root with its own default never resolves")
    func ownDefaultSkipsResolution() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [true, true],
            isOverride: [true, false],
            candidates: [[1], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [nil])
    }
}

struct CallableReferenceTargetLeanTests {
    @Test
    func exactMatchesUseAdapterAndGenericPriorityThenSymbolOrder() {
        let adaptedConcrete = SymbolID(rawValue: -2)
        let directGeneric = SymbolID(rawValue: -1)
        let firstDirectConcrete = SymbolID(rawValue: 2)
        let lastDirectConcrete = SymbolID(rawValue: 3)
        var probed: [SymbolID] = []

        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: [lastDirectConcrete, directGeneric, firstDirectConcrete, adaptedConcrete],
            expectedContext: { .functionWithRelaxedReturn },
            probe: { probe, candidate in
                #expect(probe == .exactFunction)
                probed.append(candidate)
                switch candidate {
                case adaptedConcrete: return .adapterConcrete
                case directGeneric: return .directGeneric
                default: return .directConcrete
                }
            },
            allowsUnmatched: { _ in
                Issue.record("An exact match must skip the unmatched fallback")
                return false
            }
        )

        #expect(target == firstDirectConcrete)
        #expect(probed == [adaptedConcrete, directGeneric, firstDirectConcrete, lastDirectConcrete])
    }

    @Test
    func relaxedMatchesKeepTheOriginalExactAdapterPriority() {
        let generic = SymbolID(rawValue: 0)
        let concrete = SymbolID(rawValue: 1)
        var exactProbes: [SymbolID] = []
        var relaxedProbes: [SymbolID] = []

        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: [concrete, generic],
            expectedContext: { .functionWithRelaxedReturn },
            probe: { probe, candidate in
                switch probe {
                case .exactFunction:
                    exactProbes.append(candidate)
                    return .none
                case .relaxedReturn:
                    #expect(exactProbes == [generic, concrete])
                    relaxedProbes.append(candidate)
                    return candidate == concrete ? .adapterConcrete : .directGeneric
                case .returnOnly:
                    Issue.record("A function context must skip return-only probes")
                    return .none
                }
            },
            allowsUnmatched: { _ in
                Issue.record("A relaxed match must skip the unmatched fallback")
                return false
            }
        )

        #expect(target == concrete)
        #expect(exactProbes == [generic, concrete])
        #expect(relaxedProbes == [generic, concrete])
    }

    @Test(arguments: [0, 1, 2])
    func returnContextRequiresAUniqueMatchOrAnUnmatchedSingleton(matchCount: Int) {
        let first = SymbolID(rawValue: 1)
        let second = SymbolID(rawValue: 2)
        let candidates = matchCount == 0 ? [second] : [second, first]
        var probed: [SymbolID] = []
        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: candidates,
            expectedContext: { .returnOnly },
            probe: { probe, candidate in
                #expect(probe == .returnOnly)
                probed.append(candidate)
                return matchCount == 2 || (matchCount == 1 && candidate == second) ? .directConcrete : .none
            },
            allowsUnmatched: { _ in
                Issue.record("A return-only context must skip the function fallback")
                return false
            }
        )

        #expect(target == (matchCount == 2 ? nil : second))
        #expect(probed == (matchCount == 0 ? [second] : [first, second]))
    }

    @Test(arguments: [0, 1, 2])
    func unmatchedFunctionFallbackIsOnlyProbedForASingleton(candidateCount: Int) {
        let candidate = SymbolID(rawValue: Int32.max)
        let candidates = Array(repeating: candidate, count: candidateCount)
        var contextReads = 0
        var probed = 0
        var fallbackChecks = 0

        let target = LeanParser.chooseCallableReferenceTarget(
            candidates: candidates,
            expectedContext: {
                contextReads += 1
                return .function
            },
            probe: { probe, _ in
                #expect(probe == .exactFunction)
                probed += 1
                return .none
            },
            allowsUnmatched: { symbol in
                #expect(symbol == candidate)
                fallbackChecks += 1
                return true
            }
        )

        #expect(target == (candidateCount == 1 ? candidate : nil))
        #expect(contextReads == (candidateCount == 0 ? 0 : 1))
        #expect(probed == candidateCount)
        #expect(fallbackChecks == (candidateCount == 1 ? 1 : 0))
    }
}

@Suite
struct ClassConstructorCandidateLeanTests {
    @Test
    func constructorMergePreservesCandidateOrderAndExistingExceptions() throws {
        let first = TypeID(rawValue: 1)
        let second = TypeID(rawValue: 2)
        let existing: [LeanParser.ExistingClassCallCandidate] = [
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: true, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: false,
                  lowPriority: true, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: false,
                  lowPriority: false, companionInvoke: true),
            .init(parameterTypes: [first, second], otherClassConstructor: false, hidden: false,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [], otherClassConstructor: false, hidden: true,
                  lowPriority: true, companionInvoke: true),
            .init(parameterTypes: nil, otherClassConstructor: false, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: false,
                  lowPriority: true, companionInvoke: false),
        ]

        let result = try #require(LeanParser.selectClassConstructorCandidates(
            existing: existing,
            constructorParameterTypes: [[first, second], [second, first], [first], [], nil, [first]]
        ))

        #expect(result.retained == [1, 2, 3, 4, 6, 7])
        #expect(result.appended == [1, 2, 3, 4, 5])
    }

    @Test
    func absentConstructorsLeaveHiddenAndVisibleCandidatesInOrder() throws {
        let existing: [LeanParser.ExistingClassCallCandidate] = [
            .init(parameterTypes: [], otherClassConstructor: false, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: nil, otherClassConstructor: false, hidden: false,
                  lowPriority: false, companionInvoke: false),
        ]
        let result = try #require(LeanParser.selectClassConstructorCandidates(
            existing: existing, constructorParameterTypes: []
        ))

        #expect(result.retained == [0, 1])
        #expect(result.appended.isEmpty)
    }

    @Test(arguments: [false, true])
    func outerFallbackDependsOnInheritedApplicability(hasViableInherited: Bool) throws {
        let result = try #require(LeanParser.selectAfterInheritedConstructorProbe(
            outerFallbackMembership: [true, false, true, false],
            hasViableInherited: hasViableInherited
        ))

        #expect(result == (hasViableInherited ? [1, 3] : [0, 1, 2, 3]))
    }
}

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

    @Test("Diagnostic restoration requires a recovered type that is or contains an error")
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
            retryEmittedError: false,
            recoveredIsError: false,
            recoveredContainsError: false,
            hasRemovedDiagnostics: true
        ))
    }
}

@Suite
struct CoroutineLauncherLambdaLeanMigrationTests {
    private static let kotlinX: UInt64 = 1
    private static let coroutines: UInt64 = 2
    private static let flowPackage: UInt64 = 3
    private static let channelsPackage: UInt64 = 4
    private static let testPackage: UInt64 = 5
    private static let channelFlow: UInt64 = 6
    private static let callbackFlow: UInt64 = 7
    private static let produce: UInt64 = 8
    private static let actor: UInt64 = 9
    private static let runTest: UInt64 = 10

    private func row(
        symbolName: UInt64,
        kindIsFunction: Bool = true,
        sourceBacked: Bool = true,
        hasFile: Bool = true,
        fileBundledStdlib: Bool = true,
        importedStdlib: Bool = false,
        externalLink: UInt64 = 0,
        fqLength: UInt64 = 4,
        fq: (UInt64, UInt64, UInt64, UInt64),
        argIsLambdaLiteral: Bool = true
    ) -> CoroutineLauncherLambdaInput {
        CoroutineLauncherLambdaInput(
            symbolName: symbolName,
            kindIsFunction: kindIsFunction,
            sourceBacked: sourceBacked,
            hasFile: hasFile,
            fileBundledStdlib: fileBundledStdlib,
            importedStdlib: importedStdlib,
            externalLink: externalLink,
            fqLength: fqLength,
            fq0: fq.0,
            fq1: fq.1,
            fq2: fq.2,
            fq3: fq.3,
            kotlinX: Self.kotlinX,
            coroutines: Self.coroutines,
            flowPackage: Self.flowPackage,
            channelsPackage: Self.channelsPackage,
            testPackage: Self.testPackage,
            channelFlowName: Self.channelFlow,
            callbackFlowName: Self.callbackFlow,
            produceName: Self.produce,
            actorName: Self.actor,
            runTestName: Self.runTest,
            argIsLambdaLiteral: argIsLambdaLiteral
        )
    }

    private func flowFq(_ name: UInt64) -> (UInt64, UInt64, UInt64, UInt64) {
        (Self.kotlinX, Self.coroutines, Self.flowPackage, name)
    }

    private func testFq(_ name: UInt64) -> (UInt64, UInt64, UInt64, UInt64) {
        (Self.kotlinX, Self.coroutines, Self.testPackage, name)
    }

    private func verdicts(_ rows: [CoroutineLauncherLambdaInput]) throws -> [CoroutineLauncherLambdaResult] {
        try #require(LeanParser.coroutineLauncherLambdaMarks(rows))
    }

    @Test("Every launcher builder with its exact combination marks lambda arguments")
    func positiveMatrix() throws {
        let rows = [
            row(symbolName: Self.callbackFlow, externalLink: 2, fq: flowFq(Self.callbackFlow)),
            row(symbolName: Self.runTest, externalLink: 3, fq: testFq(Self.runTest)),
        ]
        for (index, result) in try verdicts(rows).enumerated() {
            #expect(result.builderEligible, "row \(index) lost eligibility")
            #expect(result.mark, "row \(index) lost the launcher mark")
        }
    }

    @Test("Link-checked callees require their exact external link")
    func linkCheckedBuilders() throws {
        let rows = [
            row(symbolName: Self.channelFlow, externalLink: 4, fq: flowFq(Self.channelFlow)),
        ]
        #expect(try verdicts(rows).allSatisfy { !$0.builderEligible })
    }

    @Test("One batch row per argument yields independent verdicts in order")
    func batchedRows() throws {
        let builderRow = { lambda in
            row(symbolName: Self.channelFlow, externalLink: 1, fq: flowFq(Self.channelFlow), argIsLambdaLiteral: lambda)
        }
        let results = try verdicts([builderRow(true), builderRow(false), builderRow(true)])
        #expect(results.map(\.mark) == [true, false, true])
        #expect(results.map(\.builderEligible) == [true, true, true])
    }
}

@Suite
struct DefinitelyNullReceiverMemberProbeLeanMigrationTests {
    @Test
    func nullnessGateRequiresUnsafeNullableNothingReceiverBeforeDeclaredLookup() {
        #expect(
            LeanParser.definitelyNullReceiverNullnessAction(
                safeCall: false,
                lookupReceiverIsNullableNothing: false
            ) == .none
        )
        #expect(
            LeanParser.definitelyNullReceiverNullnessAction(
                safeCall: false,
                lookupReceiverIsNullableNothing: true
            ) == .queryDeclaredType
        )
    }

    @Test
    func preLookupGateRequiresTheDeclaredTypeReturnedByTheLazyLookup() {
        #expect(LeanParser.definitelyNullReceiverPreLookupAction(hasDeclaredType: false) == .none)
        #expect(LeanParser.definitelyNullReceiverPreLookupAction(hasDeclaredType: true) == .lookupDeclaredMembers)
    }

    @Test
    func candidateSelectionPrefersAccessibleCandidatesAndPreservesTheirOrder() {
        let facts = [
            DefinitelyNullReceiverCandidateFact(hasSymbol: false, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: true),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: true, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: true, isPrivate: true),
        ]
        let selection = LeanParser.definitelyNullReceiverCandidateSelection(facts: facts)
        #expect(selection.action == .resolveAccessible)
        #expect(selection.accessibleIndexes == [2, 4])
        #expect(selection.inaccessiblePrivateIndex == nil)
    }

    @Test
    func candidateSelectionUsesFirstInaccessiblePrivateOnlyWhenNoCandidateIsAccessible() {
        let facts = [
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: true),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: true),
        ]
        let selection = LeanParser.definitelyNullReceiverCandidateSelection(facts: facts)
        #expect(selection.action == .inaccessiblePrivate)
        #expect(selection.inaccessiblePrivateIndex == 1)
        #expect(selection.accessibleIndexes.isEmpty)
    }

    @Test
    func candidateSelectionFallsThroughWithoutAccessibleOrInaccessiblePrivateCandidates() {
        let facts = [
            DefinitelyNullReceiverCandidateFact(hasSymbol: false, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: false),
        ]
        let selection = LeanParser.definitelyNullReceiverCandidateSelection(facts: facts)
        #expect(selection.action == .none)
        #expect(selection.inaccessiblePrivateIndex == nil)
        #expect(selection.accessibleIndexes.isEmpty)
    }

    @Test
    func candidateSelectionRejectsMalformedRowEncoding() throws {
        let result = try #require(
            LeanParser.runScan(DefinitelyNullReceiverCandidateSelectionInput(words: [2, 1, 0, 0]))
        )
        #expect(!result.valid)
    }

    @Test
    func resolverOutcomeTreatsChosenOrAmbiguousResolutionAsUnsafeCall() {
        #expect(
            LeanParser.definitelyNullReceiverResolverOutcome(
                chosenCallee: false,
                ambiguousOverloadDiagnostic: false
            ) == .none
        )
        #expect(
            LeanParser.definitelyNullReceiverResolverOutcome(
                chosenCallee: true,
                ambiguousOverloadDiagnostic: false
            ) == .unsafeCall
        )
    }
}

@Suite
struct ExplicitImportTierLeanMigrationTests {
    private func importFact(
        _ path: [UInt64],
        alias: UInt64? = nil,
        wildcard: Bool = false
    ) -> LeanExplicitImportTierImportFact {
        LeanExplicitImportTierImportFact(path: path, aliasName: alias, isWildcard: wildcard)
    }

    private func candidate(
        _ fqName: [UInt64],
        topLevel: Bool = true,
        functionalFit: Bool = false,
        probeViable: Bool = false
    ) -> LeanExplicitImportTierCandidateFact {
        LeanExplicitImportTierCandidateFact(
            fqName: fqName,
            isTopLevelNonExtensionFunction: topLevel,
            functionalLiteralFit: functionalFit,
            probeViable: probeViable
        )
    }

    private func facts(
        imports: [LeanExplicitImportTierImportFact],
        candidates: [LeanExplicitImportTierCandidateFact],
        implicitMembers: Bool = false,
        functionalLiteral: Bool = false
    ) -> LeanExplicitImportTierFacts {
        LeanExplicitImportTierFacts(
            packagePath: [1],
            calleeName: 2,
            hasApplicableImplicitMembers: implicitMembers,
            hasFunctionalLiteralArgs: functionalLiteral,
            imports: imports,
            candidates: candidates
        )
    }

    @Test
    func typedBridgePrefersViableExplicitImportOverSamePackage() throws {
        var input = facts(
            imports: [importFact([3, 2])],
            candidates: [candidate([1, 2], probeViable: true), candidate([3, 2], probeViable: true)]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .structural)) == .candidates([1]))
        input.candidates[1].probeViable = true
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .finalSelection)) == .candidates([1]))
    }

    @Test
    func typedBridgeMatchesAliasButNotWildcard() throws {
        let aliased = facts(
            imports: [importFact([3, 9], alias: 2)],
            candidates: [candidate([1, 2]), candidate([3, 9], probeViable: true)]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: aliased, phase: .structural)) == .candidates([1]))

        let wildcard = facts(
            imports: [importFact([3], wildcard: true)],
            candidates: [candidate([1, 2]), candidate([3, 2], probeViable: true)]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: wildcard, phase: .structural)) == .fallback)
    }

    @Test
    func typedBridgeKeepsImplicitMemberAndMixedCandidateFallbacks() throws {
        let implicit = facts(
            imports: [importFact([3, 2])],
            candidates: [candidate([1, 2]), candidate([3, 2], probeViable: true)],
            implicitMembers: true
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: implicit, phase: .structural)) == .fallback)

        let mixed = facts(
            imports: [importFact([3, 2])],
            candidates: [
                candidate([1, 2]),
                candidate([3, 2], probeViable: true),
                candidate([4, 2], topLevel: false, probeViable: true),
            ]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: mixed, phase: .structural)) == .fallback)
    }

    @Test
    func typedBridgeFoldsFunctionalLiteralAndOverloadProbeFacts() throws {
        var input = facts(
            imports: [importFact([3, 2])],
            candidates: [
                candidate([3, 2]),
                candidate([1, 2], probeViable: true),
                candidate([3, 2], functionalFit: true, probeViable: true),
            ],
            functionalLiteral: true
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .applicability)) == .candidates([2]))
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .finalSelection)) == .candidates([2]))

        input.candidates[2].probeViable = false
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .finalSelection)) == .fallback)
    }
}

@Suite
struct ImplicitMemberProbeLeanMigrationTests {
    private func shape(
        _ expressionKind: ImplicitMemberProbeExpressionKind,
        binaryOperator: ImplicitMemberProbeBinaryOperator = .notBinary,
        unaryOperator: ImplicitMemberProbeUnaryOperator = .notUnary,
        unaryOperandKind: ImplicitMemberProbeExpressionKind = .other
    ) -> ImplicitMemberProbeArgumentShape {
        ImplicitMemberProbeArgumentShape(
            expressionKind: expressionKind,
            binaryOperator: binaryOperator,
            unaryOperator: unaryOperator,
            unaryOperandKind: unaryOperandKind
        )
    }

    private func methods(
        _ shapes: [ImplicitMemberProbeArgumentShape]
    ) -> [ImplicitMemberProbeAcquisitionMethod] {
        LeanParser.implicitMemberProbeAcquisitionMethods(shapes: shapes)
    }

    @Test
    func literalShapesSelectInferenceInInputOrder() {
        let literalKinds: [ImplicitMemberProbeExpressionKind] = [
            .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral,
            .floatLiteral, .doubleLiteral, .charLiteral, .nullLiteral,
            .boolLiteral, .stringLiteral,
        ]
        #expect(methods(literalKinds.map { shape($0) }) == literalKinds.map { _ in .inferLiteral })
    }

    @Test
    func exactlyBooleanBinaryOperatorsSelectBooleanType() {
        let booleanOperators: [ImplicitMemberProbeBinaryOperator] = [
            .equal, .notEqual, .identityEqual, .notIdentityEqual,
            .lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual,
            .logicalAnd, .logicalOr,
        ]
        let nonBooleanOperators: [ImplicitMemberProbeBinaryOperator] = [
            .add, .subtract, .multiply, .divide, .modulo,
            .elvis, .rangeTo, .rangeUntil, .downTo, .step,
            .bitwiseAnd, .bitwiseOr, .bitwiseXor, .shl, .shr, .ushr,
        ]
        #expect(methods(booleanOperators.map { shape(.binary, binaryOperator: $0) }) == booleanOperators.map { _ in .booleanType })
        #expect(methods(nonBooleanOperators.map { shape(.binary, binaryOperator: $0) }) == nonBooleanOperators.map { _ in .unavailable })
    }

    @Test
    func mixedBatchPreservesArgumentOrder() {
        #expect(methods([
            shape(.boolLiteral),
            shape(.nameRef),
            shape(.binary, binaryOperator: .lessThan),
            shape(.unaryExpr, unaryOperator: .unaryMinus, unaryOperandKind: .intLiteral),
            shape(.stringTemplate),
            shape(.other),
        ]) == [
            .inferLiteral,
            .inferNameRefThenCompanion,
            .booleanType,
            .inferSignedIntegerUnary,
            .stringType,
            .unavailable,
        ])
    }

    @Test
    func irrelevantOperatorFieldsDoNotChangeUnrelatedExpressionKinds() {
        #expect(methods([
            shape(.other, binaryOperator: .equal, unaryOperator: .unaryMinus, unaryOperandKind: .intLiteral),
            shape(.stringTemplate, binaryOperator: .equal, unaryOperator: .unaryMinus, unaryOperandKind: .intLiteral),
        ]) == [
            .unavailable,
            .stringType,
        ])
    }
}

@Suite
struct ImportedMethodResolutionLeanMigrationTests {
    private typealias Candidate = LeanParser.ImportedMethodCandidate
    private typealias Shape = LeanParser.ImportedMethodShape

    private let shape = Shape(arity: 1, isSuspend: false)
    private let suspended = Shape(arity: 1, isSuspend: true)
    private let twoParameters = Shape(arity: 2, isSuspend: false)

    @Test func compactResolutionDoesNotLoadSignatures() {
        let high = Candidate(
            symbol: SymbolID(rawValue: 9), compact: .function(shape, signature: "F1<Lcafé;,U>"), shellShape: shape
        )
        let low = Candidate(
            symbol: SymbolID(rawValue: 2), compact: .function(shape, signature: "F1<T31,U>"), shellShape: shape
        )
        let wrongSuspend = Candidate(
            symbol: SymbolID(rawValue: 1), compact: .function(suspended, signature: "F1<Lcafé;,U>"),
            shellShape: suspended
        )
        let wrongKind = Candidate(symbol: SymbolID(rawValue: 0), compact: .other, shellShape: nil)

        func resolve(_ candidates: [Candidate], _ signature: String?) -> SymbolID? {
            LeanParser.resolveImportedMethod(shape: shape, typeSignature: signature, candidates: candidates) { _ in
                Issue.record("Unexpected member materialization")
                return nil
            } mangle: { _ in
                Issue.record("Unexpected signature mangling")
                return ""
            }
        }

        #expect(resolve([wrongKind, wrongSuspend], nil) == nil)
        #expect(resolve([wrongSuspend, high], "F1<T4,U>") == high.symbol)
        #expect(resolve([high, low], "F1<Lcafe\u{301};,U>") == high.symbol)
        #expect(resolve([high, low], "") == low.symbol)
        #expect(resolve([high, low], nil) == low.symbol)
        let duplicateExact = Candidate(symbol: low.symbol, compact: high.compact, shellShape: shape)
        #expect(resolve([high, duplicateExact], "F1<Lcafé;,U>") == low.symbol)
    }

    @Test func materializedExactPrecedesCanonicalAndIndexedExact() {
        let canonical = Candidate(
            symbol: SymbolID(rawValue: 4), compact: .function(shape, signature: "F1<T7,T7>"), shellShape: shape
        )
        let exact = Candidate(symbol: SymbolID(rawValue: 11), compact: .absent, shellShape: nil)
        let indexedExact = Candidate(
            symbol: SymbolID(rawValue: 2), compact: .function(shape, signature: "F1<T9,T9>"), shellShape: shape
        )
        let rejectedShell = Candidate(symbol: SymbolID(rawValue: 1), compact: .absent, shellShape: suspended)
        let wrongArity = Candidate(symbol: SymbolID(rawValue: 3), compact: .absent, shellShape: nil)

        func resolve(includeExact: Bool, repeatTypeParameter: Bool = true) -> SymbolID? {
            var loads: [SymbolID] = []
            let result = LeanParser.resolveImportedMethod(
                shape: shape, typeSignature: "F1<T9,T9>",
                candidates: [exact, rejectedShell, indexedExact, canonical, wrongArity]
            ) { symbol in
                loads.append(symbol)
                if symbol == wrongArity.symbol { return twoParameters }
                if symbol == indexedExact.symbol || (symbol == exact.symbol && !includeExact) { return nil }
                return shape
            } mangle: { symbol in
                if symbol == exact.symbol { return "F1<T9,T9>" }
                #expect(symbol == canonical.symbol)
                return repeatTypeParameter ? "F1<T-7,T-7>" : "F1<T-7,T-6>"
            }
            #expect(loads == [exact.symbol, indexedExact.symbol, canonical.symbol, wrongArity.symbol])
            return result
        }

        #expect(resolve(includeExact: true) == exact.symbol)
        #expect(resolve(includeExact: false) == canonical.symbol)
        #expect(resolve(includeExact: false, repeatTypeParameter: false) == indexedExact.symbol)
    }

    @Test func canonicalMissUsesLowestLoadedSymbolThenLowestIndexedSymbol() {
        let high = Candidate(
            symbol: SymbolID(rawValue: 9), compact: .function(shape, signature: "F1<I,U>"), shellShape: shape
        )
        let low = Candidate(
            symbol: SymbolID(rawValue: 3), compact: .function(shape, signature: "F1<J,U>"), shellShape: shape
        )
        let mismatched = Candidate(symbol: SymbolID(rawValue: 2), compact: .other, shellShape: nil)

        for loadHigh in [true, false] {
            let selected = LeanParser.resolveImportedMethod(
                shape: shape, typeSignature: "F1<Z,U>", candidates: [high, mismatched, low]
            ) { symbol in
                if symbol == mismatched.symbol { return suspended }
                return symbol == high.symbol && loadHigh ? shape : nil
            } mangle: { symbol in
                #expect(symbol == high.symbol)
                return "F1<I,U>"
            }
            #expect(selected == (loadHigh ? high.symbol : low.symbol))
        }
    }

    @Test func aMemberLoadCanResolveItsOwnersLayoutRecursively() {
        let compact = Candidate(
            symbol: SymbolID(rawValue: 9), compact: .function(shape, signature: nil), shellShape: shape
        )
        let member = Candidate(symbol: SymbolID(rawValue: 2), compact: .absent, shellShape: nil)
        let selected = LeanParser.resolveImportedMethod(
            shape: shape, typeSignature: nil, candidates: [member]
        ) { _ in
            let nested = LeanParser.resolveImportedMethod(
                shape: shape, typeSignature: nil, candidates: [compact]
            ) { _ in
                Issue.record("Unexpected recursive member materialization")
                return nil
            } mangle: { _ in
                Issue.record("Unexpected recursive mangling")
                return ""
            }
            #expect(nested == compact.symbol)
            return shape
        } mangle: { _ in
            Issue.record("Unexpected signature mangling")
            return ""
        }
        #expect(selected == member.symbol)
    }
}

@Suite
struct InferredPropertyPublicationLeanTests {
    @Test func publicationDecodesEveryOutcome() {
        let location = SourceLocation(file: .invalid, offset: 0)
        let range = SourceRange(start: location, end: location)
        let name = InternedString(rawValue: 0)
        let expr = ExprID(rawValue: 0)
        func property(initializer: ExprID?, getterBody: FunctionBody) -> PropertyDecl {
            PropertyDecl(
                range: range,
                name: name,
                modifiers: [],
                typeParams: [],
                type: nil,
                isVar: false,
                initializer: initializer,
                getter: PropertyAccessorDecl(range: range, kind: .getter, body: getterBody),
                setter: nil,
                delegateExpression: nil,
                receiverType: nil,
                contextReceivers: [],
                explicitBackingField: nil
            )
        }
        #expect(LeanParser.inferredPropertyPublication(property(initializer: nil, getterBody: .expr(expr, range))) == .getter)
        #expect(LeanParser.inferredPropertyPublication(property(initializer: expr, getterBody: .block([], range))) == .initializer)
        #expect(LeanParser.inferredPropertyPublication(property(initializer: expr, getterBody: .unit)) == .ineligible)
    }
}

@Suite
struct MemberPropertyRecheckLeanTests {
    @Test(arguments: Array(UInt8(0) ..< 32))
    func matchesPreviousSchedule(flags: UInt8) throws {
        let binding = try #require(MemberPropertyRecheckScalar(resolve: LeanParser.resolveFeatureSymbol))
        let input = MemberPropertyRecheckInput(
            hasGetter: flags & 1,
            hasInitializer: (flags >> 1) & 1,
            hasDelegate: (flags >> 2) & 1,
            hasBackingField: (flags >> 3) & 1,
            hasNestedClasses: (flags >> 4) & 1
        )
        let accessorRecheck = input.hasGetter == 1 && input.hasInitializer == 0
            && input.hasDelegate == 0 && input.hasBackingField == 0
        let nestedClassRecheck = input.hasNestedClasses == 1 && (input.hasInitializer == 1 || input.hasDelegate == 1)

        let result = try #require(binding.call(input))
        #expect(result.recheck == (accessorRecheck || nestedClassRecheck ? 1 : 0))
    }
}

@Suite
struct NormalCompletionLeanTests {
    private struct Probe: Equatable {
        let query: LeanParser.CompletionQuery
        let index: Int
        let answer: Bool

        init(_ query: LeanParser.CompletionQuery, _ answer: Bool, index: Int = 0) {
            self.query = query
            self.index = index
            self.answer = answer
        }
    }

    private func check(
        _ shape: LeanParser.CompletionShape, inlined: Bool = false, count: Int = 0,
        _ expected: Bool, _ probes: [Probe], sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        var visited: [Probe] = []
        let actual = LeanParser.normalCompletion(shape, inlined: inlined, count: count) { query, index in
            let answer = probes.first { $0.query == query && $0.index == index }?.answer ?? false
            visited.append(Probe(query, answer, index: index))
            return answer
        }
        #expect(actual == expected, sourceLocation: sourceLocation)
        #expect(visited == probes, sourceLocation: sourceLocation)
    }

    @Test func ifChecksConditionBeforeSelectingAnAlternative() {
        check(.ifExpr, false, [.init(.isNothing, false), .init(.primary, false)])
        check(.ifExpr, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.secondary, true),
        ])
        check(.ifExpr, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.secondary, false), .init(.tail, true),
        ])
    }

    @Test func whenChecksExhaustivenessOnlyAfterItsSubject() {
        check(.whenExpr, count: 3, false, [.init(.isNothing, false), .init(.primary, false)])
        check(.whenExpr, count: 3, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.isExhaustive, false),
        ])
        check(.whenExpr, count: 3, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.isExhaustive, true),
            .init(.alternative, false), .init(.alternative, true, index: 1),
        ])
        check(.whenExpr, count: 1, false, [
            .init(.isNothing, false), .init(.primary, true), .init(.isExhaustive, true),
            .init(.alternative, false), .init(.tail, false),
        ])
    }

    @Test func finallyCanSkipTheTryBodyAndAllCatches() {
        check(.tryExpr, count: 3, false, [.init(.isNothing, false), .init(.finallyBody, false)])
        check(.tryExpr, count: 3, true, [
            .init(.isNothing, false), .init(.finallyBody, true), .init(.primary, true),
        ])
        check(.tryExpr, inlined: true, count: 3, true, [
            .init(.finallyBody, true), .init(.primary, false), .init(.alternative, true),
        ])
    }

    @Test func inlineReturnsSkipIrrelevantTypeAndBlockQueries() {
        check(.returnExpr, inlined: true, false, [.init(.returnsThroughLambda, true)])
        check(.returnExpr, inlined: true, true, [
            .init(.returnsThroughLambda, false), .init(.hasLambdaReturnTarget, true),
        ])
        check(.returnExpr, inlined: true, false, [
            .init(.returnsThroughLambda, false), .init(.hasLambdaReturnTarget, false), .init(.isNothing, true),
        ])
        check(.block, inlined: true, count: 3, true, [.init(.directBlockReturn, true)])
        check(.block, inlined: true, count: 3, true, [
            .init(.directBlockReturn, false), .init(.containsBlockReturn, false), .init(.alternative, true),
            .init(.directBlockReturn, false, index: 1), .init(.containsBlockReturn, true, index: 1),
        ])
        check(.block, inlined: true, count: 3, false, [
            .init(.directBlockReturn, false), .init(.containsBlockReturn, false), .init(.alternative, false),
        ])
        check(.block, count: 1, true, [
            .init(.isNothing, false), .init(.alternative, true), .init(.tail, true),
        ])
    }

    @Test func callInspectsInlineBodiesOnlyAfterItsArgumentsComplete() {
        check(.call, count: 2, false, [
            .init(.isNothing, false), .init(.primary, true),
            .init(.alternative, true), .init(.alternative, false, index: 1),
        ])
        check(.call, count: 3, false, [
            .init(.isNothing, false), .init(.primary, true),
            .init(.alternative, true), .init(.alternative, true, index: 1), .init(.alternative, true, index: 2),
            .init(.hasInlineSignature, true), .init(.inlineBodyCompletes, false),
        ])
    }

    @Test func guardedIndexingSkipsIndicesAndAssignmentValue() {
        check(.indexed, count: 2, true, [
            .init(.isNothing, false), .init(.guardedReceiver, true), .init(.primary, true),
        ])
        check(.indexed, count: 2, false, [
            .init(.isNothing, false), .init(.guardedReceiver, false), .init(.primary, true),
            .init(.alternative, false),
        ])
    }
}

struct PropertyModifierTargetTests {
    private func target(
        local: Bool = false,
        delegated: Bool = false,
        abstract: Bool = false,
        expectModifier: Bool = false,
        inInterface: Bool = false,
        mutable: Bool = false,
        initialized: Bool = false,
        explicit: Bool = false,
        typed: Bool = true,
        body: Bool = true,
        readsField: Bool? = nil
    ) -> LeanBindings.Runtime.PropertyModifierTarget.Target {
        let input = PropertyModifierTargetInput(
            isLocal: local,
            hasDelegate: delegated,
            isAbstract: abstract,
            isExpect: expectModifier,
            inInterface: inInterface,
            isMutable: mutable,
            hasInitializer: initialized,
            hasExplicitField: explicit,
            hasType: typed,
            getterHasBody: body,
            getterUsesField: readsField
        )
        let binding = PropertyModifierTargetScalar(resolve: LeanParser.resolveFeatureSymbol)
        return requireLeanResult(binding?.call(input)).target
    }

    @Test func siteAndDelegationTakePrecedenceOverStorage() {
        #expect(target(local: true, delegated: true) == .localVariable)
        #expect(target(delegated: true, inInterface: true) == .delegated)
        #expect(target(abstract: true, initialized: true) == .fieldless)
        #expect(target(expectModifier: true, explicit: true) == .fieldless)
        #expect(target(inInterface: true, mutable: true) == .fieldless)
    }

    @Test func knownStorageSkipsGetterInspection() {
        #expect(target(mutable: true) == .backed)
        #expect(target(initialized: true) == .backed)
        #expect(target(explicit: true) == .backed)
        #expect(target(body: false) == .backed)
        #expect(target(typed: false) == .fieldless)
    }

    @Test func onlyUnresolvedTypedGettersNeedInspection() {
        #expect(target() == .inspectGetter)
        #expect(target(readsField: true) == .backed)
        #expect(target(readsField: false) == .fieldless)
    }
}

@Suite("Range source member resolution Lean migration")
struct RangeSourceMemberResolutionLeanMigrationTests {
    private typealias Planner = LeanRangeSourceMemberResolutionPlanner
    private typealias PrimitiveType = LeanRangeSourceMemberResolutionPlanner.PrimitiveType

    private func resolve(
        hasClassType: Bool = false,
        nominalKind: MemberDispatchReceiverKind? = nil,
        isRangeExpr: Bool = true,
        allowSyntacticRangeExpression: Bool = false,
        isFloatingPointRangeExpr: Bool = false,
        isCharRangeExpr: Bool = false,
        isULongRangeExpr: Bool = false,
        isUIntRangeExpr: Bool = false,
        primitiveType: PrimitiveType = .none,
        isDownTo: Bool = false
    ) -> LeanRangeSourceMemberResolution {
        Planner.resolve(
            hasClassType: hasClassType,
            nominalKind: nominalKind,
            isRangeExpr: isRangeExpr,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression,
            isFloatingPointRangeExpr: isFloatingPointRangeExpr,
            isCharRangeExpr: isCharRangeExpr,
            isULongRangeExpr: isULongRangeExpr,
            isUIntRangeExpr: isUIntRangeExpr,
            primitiveType: primitiveType,
            isDownTo: isDownTo
        )
    }

    @Test("Nominal class receiver kind wins over syntax and scalar type evidence")
    func nominalClassPriority() {
        let result = resolve(
            hasClassType: true,
            nominalKind: .longRange,
            isFloatingPointRangeExpr: true,
            isCharRangeExpr: true,
            isULongRangeExpr: true,
            isUIntRangeExpr: true,
            primitiveType: .int
        )
        #expect(result.markerKind == .longRange)
        #expect(result.receiverKind == .longRange)
        #expect(result.lookupTypeKind == .longRange)
    }

    @Test("A non-range class receiver does not use the scalar syntactic fallback")
    func userDefinedRangeClassSuppression() {
        let result = resolve(
            hasClassType: true,
            nominalKind: nil,
            isCharRangeExpr: true,
            isULongRangeExpr: true,
            isUIntRangeExpr: true,
            primitiveType: .int
        )
        #expect(result.markerKind == nil)
        #expect(result.receiverKind == nil)
        #expect(result.lookupTypeKind == nil)
    }

    @Test("Syntactic range evidence is gated and floating point ranges are excluded")
    func syntacticGateAndFloatingPointExclusion() {
        #expect(resolve(isRangeExpr: false, primitiveType: .int).lookupTypeKind == nil)
        #expect(resolve(
            isRangeExpr: false,
            allowSyntacticRangeExpression: true,
            primitiveType: .int
        ).lookupTypeKind == .intRange)
        #expect(resolve(isFloatingPointRangeExpr: true, primitiveType: .int).lookupTypeKind == nil)
    }

    @Test("Unsigned range markers precede signed primitive fallback types")
    func unsignedPriority() {
        #expect(resolve(isULongRangeExpr: true, primitiveType: .int).lookupTypeKind == .ulongRange)
        #expect(resolve(isUIntRangeExpr: true, primitiveType: .long).lookupTypeKind == .uintRange)
        #expect(resolve(primitiveType: .ulong).lookupTypeKind == .ulongRange)
        #expect(resolve(primitiveType: .uint).lookupTypeKind == .uintRange)
    }

    @Test("downTo promotes range lookup types to progression types")
    func downToProgressionPromotion() {
        let intResult = resolve(primitiveType: .int, isDownTo: true)
        #expect(intResult.markerKind == .intRange)
        #expect(intResult.receiverKind == .intProgression)
        #expect(intResult.lookupTypeKind == .intProgression)

        let uintResult = resolve(isUIntRangeExpr: true, primitiveType: .uint, isDownTo: true)
        #expect(uintResult.markerKind == .uintRange)
        #expect(uintResult.receiverKind == .uintProgression)
        #expect(uintResult.lookupTypeKind == .uintProgression)
    }

    @Test("Lookup type selection rejects collection-like receiver kinds")
    func lookupTypeRejectsNonRangeKinds() {
        let result = resolve(hasClassType: true, nominalKind: .iterable)
        #expect(result.markerKind == .iterable)
        #expect(result.receiverKind == .iterable)
        #expect(result.lookupTypeKind == nil)
    }

    @Test("Generated word binding resolves through typed dispatch")
    func generatedBindingRoundTrip() {
        let input = RangeSourceMemberResolutionInput(
            hasClassType: false,
            nominalKind: 0,
            isRangeExpr: true,
            allowSyntacticRangeExpression: false,
            isFloatingPointRangeExpr: false,
            isCharRangeExpr: false,
            isULongRangeExpr: true,
            isUIntRangeExpr: false,
            primitiveType: 1,
            isDownTo: true
        )
        let result = LeanParser.runWordBatch([input])?.first
        #expect(result?.markerKind == 5)
        #expect(result?.receiverKind == 10)
        #expect(result?.lookupTypeKind == 10)
    }
}

@Suite
struct TypeVariableSearchLeanMigrationTests {
    @Test func findsVariablesInProjectedAndEnclosingTypeArguments() {
        let types = TypeSystem()
        let resolver = OverloadResolver()
        let parameter = SymbolID(rawValue: 1)
        let nominal = SymbolID(rawValue: 2)
        let mapping = [parameter: TypeVarID(rawValue: 0)]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: parameter,
            capture: CapturedTypeBounds(
                identity: 1, lower: types.nothingType, upper: variable, writeForbidden: true
            )
        )))
        let distinct = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 3))))
        let concrete = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star, .in(captured), .out(distinct)]
        )))
        let enclosing = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.out(variable)]
        )))
        let reflective = types.makeKClassType(argument: enclosing)
        let intersection = types.make(.intersection([concrete, reflective]))

        let containing = [variable, enclosing, reflective, intersection] + [
            TypeArg.invariant(variable), .in(variable), .out(variable),
        ].map { types.make(.classType(ClassType(classSymbol: nominal, args: [$0]))) }
        for type in containing {
            #expect(resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
        for type in [captured, distinct, concrete, TypeID.invalid] {
            #expect(!resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
        #expect(!resolver.containsTypeVariable(intersection, typeVarBySymbol: [:], typeSystem: types))
    }

    @Test func findsVariablesInEveryFunctionTypePosition() {
        let types = TypeSystem()
        let resolver = OverloadResolver()
        let parameter = SymbolID(rawValue: 1)
        let mapping = [parameter: TypeVarID(rawValue: 0)]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let concrete = types.anyType
        let functions = [
            FunctionType(contextReceivers: [concrete, variable], params: [], returnType: concrete),
            FunctionType(receiver: variable, params: [], returnType: concrete),
            FunctionType(params: [], returnType: variable),
            FunctionType(params: [concrete, variable], returnType: concrete),
            FunctionType(params: [], returnType: concrete, throws: [concrete, variable]),
        ]
        for function in functions {
            let type = types.make(.functionType(function))
            #expect(resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
    }

    @Test func loadsNodesDepthFirstAndStopsAtTheFirstMatch() {
        let ids = (0 ..< 5).map { TypeID(rawValue: Int32($0)) }
        let nodes: [LeanParser.TypeVariableNode] = [
            .children([ids[1], ids[4]]),
            .children([ids[0], ids[2], ids[2], ids[3]]),
            .parameter(isMapped: true, isCaptured: true),
            .parameter(isMapped: true, isCaptured: false),
            .children([]),
        ]
        var visited: [TypeID] = []
        let result = LeanParser.containsTypeVariable(root: ids[0]) { type in
            visited.append(type)
            return nodes[Int(type.rawValue)]
        }
        #expect(result == true)
        #expect(visited == Array(ids.prefix(4)))
    }
}

@Suite
struct WhenCoverageInputSelectionLeanTests {
    @Test func testLeanSelectionMatchesCoverageRecordingRules() {
        for kind in WhenCoverageInputKind.allCases {
            for valueIsTrue in [false, true] {
                for conditionTypeIsBoolean in [false, true] {
                    for checksSubject in [false, true] {
                        for hasTargetType in [false, true] {
                            for isNegated in [false, true] {
                                for isGuarded in [false, true] {
                                    let actual = LeanParser.whenCoverageInputActions(
                                        kind: kind,
                                        valueIsTrue: valueIsTrue,
                                        conditionTypeIsBoolean: conditionTypeIsBoolean,
                                        checksSubject: checksSubject,
                                        hasTargetType: hasTargetType,
                                        isNegated: isNegated,
                                        isGuarded: isGuarded
                                    )
                                    #expect(actual == expectedActions(
                                        kind: kind,
                                        valueIsTrue: valueIsTrue,
                                        conditionTypeIsBoolean: conditionTypeIsBoolean,
                                        checksSubject: checksSubject,
                                        hasTargetType: hasTargetType,
                                        isNegated: isNegated,
                                        isGuarded: isGuarded
                                    ))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func expectedActions(
        kind: WhenCoverageInputKind,
        valueIsTrue: Bool,
        conditionTypeIsBoolean: Bool,
        checksSubject: Bool,
        hasTargetType: Bool,
        isNegated: Bool,
        isGuarded: Bool
    ) -> WhenCoverageInputActions {
        guard !isGuarded else { return [] }
        switch kind {
        case .booleanLiteral:
            var actions: WhenCoverageInputActions = [.symbolName]
            if conditionTypeIsBoolean {
                actions.insert(valueIsTrue ? .trueCase : .falseCase)
            }
            return actions
        case .nullLiteral:
            return [.nullCase]
        case .nameReference, .zeroArgumentMemberCall:
            return [.symbolName]
        case .isCheck:
            guard checksSubject, hasTargetType else { return [] }
            return isNegated ? [.negatedTypeCheck] : [.positiveTypeCheck]
        case .other:
            return []
        }
    }
}
