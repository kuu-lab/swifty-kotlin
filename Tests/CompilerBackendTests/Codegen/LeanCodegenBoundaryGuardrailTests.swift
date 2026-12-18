import Foundation
@testable import CompilerCore
import Testing

@Suite
struct GCRootLivenessPlannerTests {
    @Test(arguments: [1, 63, 64, 65, 129])
    func blockRowsMatchInstructionLiveness(rootCount: Int) throws {
        let edges = [[1, 2], [2], [1, 3], [], [4]]
        let instructionEdges = [[1], [2, 4], [3], [4], [5], [2, 6], [], [7]]
        let starts = [0, 2, 4, 6, 7]
        let ends = [1, 3, 5, 6, 7]
        let uses = [[0, 64], [1], [63], [0, 128], [64], [1, 128], [128], [63, 64]]
            .map { $0.filter { $0 < rootCount } }
        let defs = [[0], [64], [128], [63], [1], [0], [], [63]]
            .map { $0.filter { $0 < rootCount } }
        let reference = try #require(LeanCoroutineLivenessPlanner.solve(
            successors: instructionEdges, uses: uses, defs: defs, variableCount: rootCount
        ))
        let packed = try #require(LeanGCRootLivenessPlanner.packedRows(
            rootCount: rootCount, blockStarts: starts, successors: edges, uses: uses, defs: defs
        ))
        let words = (rootCount + 63) / 64
        var expected = [UInt64](repeating: 0, count: starts.count * words * 2)
        for block in starts.indices {
            for bit in reference.liveIn[starts[block]] {
                expected[block * words + bit / 64] |= 1 << (bit % 64)
            }
            for bit in reference.liveOut[ends[block]] {
                expected[(starts.count + block) * words + bit / 64] |= 1 << (bit % 64)
            }
        }
        #expect(packed == expected)
    }
}

@Suite
struct NativeNullableZeroTests {
    @Test
    func rawRepresentationsKeepZeroDistinctFromNull() {
        func preserves(_ kind: TypeKind?, isEnum: Bool = false, isCharset: Bool = false) -> Bool {
            LeanNativeNullableZero.preservesZero(kind, isEnum: isEnum, isCharset: isCharset)
        }
        #expect(preserves(.primitive(.int, .nullable)))
        #expect(preserves(.primitive(.long, .platformType)))
        #expect(!preserves(.primitive(.int, .nonNull)))
        #expect(preserves(.unit))
        #expect(preserves(.nullableUnit))
        #expect(preserves(.platformUnit))
        let nominal = TypeKind.classType(ClassType(classSymbol: SymbolID(rawValue: 1), nullability: .nullable))
        #expect(preserves(nominal, isEnum: true))
        #expect(preserves(nominal, isCharset: true))
        #expect(!preserves(nominal))
        #expect(!preserves(.any(.nullable)))
        #expect(!preserves(nil))
    }

    @Test
    func nativeElvisPreservesScalarZeroButFallsBackForNull() throws {
        try assertKotlinOutput(
            """
            enum class Choice { FIRST, SECOND }
            fun number(x: Int?): Int = x ?: 42
            fun ordinal(x: Choice?): Int = (x ?: Choice.SECOND).ordinal
            fun encoding(x: Charset?): String = (x ?: Charsets.UTF_16).name()
            fun text(x: String?): String = x ?: "fallback"
            fun main() {
                println(number(0))
                println(number(null))
                println(ordinal(Choice.FIRST))
                println(ordinal(null))
                println(encoding(Charsets.UTF_8))
                println(encoding(null))
                println(text(null))
            }
            """,
            moduleName: "NativeNullableZero",
            expected: "0\n42\n0\n1\nUTF-8\nUTF-16\nfallback\n"
        )
    }
}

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
