@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite("Nullability subtype planner")
struct NullabilitySubtypePlannerTests {
    @Test("Planner encodes nullable and platform ordinals")
    func encodesNullabilityOrdinals() {
        #expect(!LeanNullabilitySubtypePlanner.accepted(lhs: .nullable, rhs: .nonNull))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .platformType, rhs: .nonNull))
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = NullabilitySubtypeScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(NullabilitySubtypeScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = NullabilitySubtypeScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(NullabilitySubtypeInput(
            lhs: .nonNull, rhs: .nullable
        ))?.accepted == true)
        #expect(scalar?.call(NullabilitySubtypeInput(
            lhs: .nullable, rhs: .nonNull
        ))?.accepted == false)
    }

}

@Suite("Subtype decomposition planner")
struct SubtypeDecompositionPlannerTests {
    @Test("Variable inequality requires both sides non-null and bottom bound only for nullable")
    func structuralProperties() {
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: false, shape: .typeParamNonNull) == .varToVar)
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: true, shape: .nothingNullable) == .nothingToVar)
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: false, shape: .nothingNullable) == .subtypeToVar)
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: true, shape: .other) == .nonNullSubtypeToVar)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SubtypeDecompositionScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SubtypeDecompositionScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SubtypeDecompositionScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(SubtypeDecompositionInput(
            rightIsNullable: false,
            shape: .typeParamNonNull
        ))?.decomposition == .varToVar)
    }

}

@Suite("Lub nullability planner")
struct LubNullabilityPlannerTests {
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = LubNullabilityScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(LubNullabilityScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = LubNullabilityScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(LubNullabilityInput(anyMarked: false, anyCapable: false, baseCapable: false))?.decision == .plain)
        #expect(scalar?.call(LubNullabilityInput(anyMarked: true, anyCapable: false, baseCapable: false))?.decision == .wrapped)
    }

    @Test("Planner keeps any-capable and base-capable in their own slots")
    func capabilityArgumentOrder() {
        #expect(LeanLubNullabilityPlanner.shouldWrap(anyMarked: false, anyCapable: true, baseCapable: false))
    }

}

@Suite
struct CovariantPairLUBTests {
    private let declarations = """
        open class Module
        class A: Module()
        class B: Module()
        class Other
        class Pair<out F, out S>(val first: F, val second: S)
        """

    @Test
    func infersCommonParentWithoutExpectedReturnType() throws {
        let source = declarations + """

            fun choose(flag: Boolean) = if (flag) Pair("x", A()) else Pair("x", B())
            fun probe(flag: Boolean): Pair<String, Module> = choose(flag)
            fun reversed(flag: Boolean) = if (flag) Pair("x", B()) else Pair("x", A())
            fun probeReversed(flag: Boolean): Pair<String, Module> = reversed(flag)
            fun nullable(flag: Boolean, a: A?) = if (flag) Pair("x", a) else Pair("x", B())
            fun probeNullable(flag: Boolean, a: A?): Pair<String, Module?> = nullable(flag, a)
            fun unrelated(flag: Boolean) = if (flag) Pair("x", A()) else Pair("x", Other())
            fun probeUnrelated(flag: Boolean): Pair<String, Any> = unrelated(flag)
            open class Base<out T>(val value: T)
            class Left<T>(value: T): Base<T>(value)
            class Right<T>(value: T): Base<T>(value)
            fun inherited(flag: Boolean) = if (flag) Left(A()) else Right(B())
            fun probeInherited(flag: Boolean): Base<Module> = inherited(flag)
            """
        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun choose(flag: Boolean) = if (flag) Pair(\"x\", A()) else Pair(\"x\", B())\nfun bad(flag: Boolean): Pair<String, A> = choose(flag)",
        "fun choose(flag: Boolean) = if (flag) Pair(\"x\", A()) else Pair(\"x\", Other())\nfun bad(flag: Boolean): Pair<String, Module> = choose(flag)",
        "fun choose(flag: Boolean, a: A?) = if (flag) Pair(\"x\", a) else Pair(\"x\", B())\nfun bad(flag: Boolean, a: A?): Pair<String, Module> = choose(flag, a)",
        "class Box<T>(val value: T)\nfun choose(flag: Boolean) = if (flag) Box(A()) else Box(B())\nfun bad(flag: Boolean): Box<Module> = choose(flag)",
        "class Sink<in T>\nfun choose(flag: Boolean) = if (flag) Sink<A>() else Sink<B>()\nfun bad(flag: Boolean): Sink<Module> = choose(flag)",
    ])
    func rejectsNarrowerOrIncompatibleResults(probe: String) throws {
        try withTemporaryFile(contents: declarations + "\n" + probe) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)
            #expect(context.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"])
        }
    }
}

@Suite("GLB decision planner")
struct GlbPlannerTests {
    @Test("Empty yields error, homogeneous dominates, intersection is the fallthrough")
    func structuralProperties() {
        #expect(LeanGlbPlanner.decide(
            isEmpty: true, allEqual: false, containsNothing: false,
            containsNullableNothing: false, nullableNothingSubsumesAll: false
        ) == .errorType)
        #expect(LeanGlbPlanner.decide(
            isEmpty: false, allEqual: true, containsNothing: true,
            containsNullableNothing: true, nullableNothingSubsumesAll: true
        ) == .singleType)
        #expect(LeanGlbPlanner.decide(
            isEmpty: false, allEqual: false, containsNothing: true,
            containsNullableNothing: true, nullableNothingSubsumesAll: true
        ) == .nullableNothing)
        #expect(LeanGlbPlanner.decide(
            isEmpty: false, allEqual: false, containsNothing: false,
            containsNullableNothing: true, nullableNothingSubsumesAll: true
        ) == .intersection)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = GlbDecisionScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(GlbDecisionScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = GlbDecisionScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        let input = GlbDecisionInput(isEmpty: false, allEqual: false, containsNothing: false, containsNullableNothing: false, nullableNothingSubsumesAll: false)
        #expect(scalar?.call(input)?.decision == .intersection)
        let single = GlbDecisionInput(isEmpty: false, allEqual: true, containsNothing: false, containsNullableNothing: false, nullableNothingSubsumesAll: false)
        #expect(scalar?.call(single)?.decision == .singleType)
    }

}

@Suite("Capture variance composition planner")
struct CaptureVariancePlannerTests {
    private typealias Variance = LeanCaptureVariancePlanner.Variance

    @Test("Planner decodes every composed variance")
    func decodesEveryComposedVariance() {
        let cases: [(Variance, Variance, Variance)] = [
            (.out, .out, .out),
            (.out, .in, .in),
            (.in, .invariant, .invariant),
        ]
        for (outer, inner, expected) in cases {
            #expect(LeanCaptureVariancePlanner.compose(outer, with: inner) == expected, "\(outer)/\(inner)")
        }
    }

    @Test("Missing scalar symbol falls back without disabling other features")
    func missingSymbolResolution() {
        let unavailable = CaptureVarianceScalar { _ in nil }
        #expect(unavailable == nil)
        var resolved: [String] = []
        let selective = CaptureVarianceScalar { name in
            resolved.append(name)
            return nil
        }
        #expect(selective == nil)
        #expect(resolved.count == 1)
        let present = CaptureVarianceScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(present != nil)
    }

    @Test("Direct generated binding composes valid variance pairs")
    func directGeneratedBinding() throws {
        let scalar = try #require(CaptureVarianceScalar(resolve: LeanParser.resolveFeatureSymbol))
        let expectations: [(LeanBindings.CaptureVariance, LeanBindings.CaptureVariance, LeanBindings.CaptureVariance)] = [
            (.out, .out, .out), (.out, .input, .input), (.input, .out, .input), (.input, .input, .out),
            (.invariant, .out, .invariant), (.out, .invariant, .invariant), (.invariant, .invariant, .invariant),
            (.input, .invariant, .invariant), (.invariant, .input, .invariant)
        ]
        for (outer, inner, expected) in expectations {
            let result = scalar.call(CaptureVarianceInput(outer: outer, inner: inner))
            #expect(result?.variance == expected, "\(outer)/\(inner)")
        }
    }
}

@Suite("Projection subtype planner")
struct ProjectionSubtypePlannerTests {
    @Test("Star and invalid settle structurally; polarity mismatch is rejected")
    func structuralProperties() {
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .invariant, rhs: .star, forward: false, backward: false))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .invalid, rhs: .star, forward: true, backward: true))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .star, rhs: .invariant, forward: true, backward: true))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .out, rhs: .in, forward: true, backward: true))
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .out, rhs: .out, forward: true, backward: false))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .out, rhs: .out, forward: false, backward: true))
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .in, rhs: .in, forward: false, backward: true))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .invariant, rhs: .invariant, forward: true, backward: false))
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .invariant, rhs: .invariant, forward: true, backward: true))
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = ProjectionSubtypeScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(ProjectionSubtypeScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = ProjectionSubtypeScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(ProjectionSubtypeInput(
            lhs: .invariant, rhs: .invariant, oracleForward: true, oracleBackward: true
        ))?.accepted == true)
        #expect(scalar?.call(ProjectionSubtypeInput(
            lhs: .invariant, rhs: .invariant, oracleForward: false, oracleBackward: true
        ))?.accepted == false)
    }

}
