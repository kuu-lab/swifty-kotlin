@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite("Nullability subtype planner")
struct NullabilitySubtypePlannerTests {
    private typealias Tag = LeanNullabilitySubtypePlanner.Tag

    @Test("Authoritative decision matches fallback on the full 3x3 lattice")
    func parityWithFallback() {
        for lhs in [Tag.nonNull, .nullable, .platformType] {
            for rhs in [Tag.nonNull, .nullable, .platformType] {
                let lean = LeanNullabilitySubtypePlanner.accepted(lhs: lhs, rhs: rhs)
                let legacy = LeanNullabilitySubtypePlanner.fallback(lhs: lhs, rhs: rhs)
                #expect(lean == legacy, "\(lhs) \(rhs)")
            }
        }
    }

    @Test("Nullable-to-nonNull is the unique rejected pair")
    func latticeProperties() {
        #expect(!LeanNullabilitySubtypePlanner.accepted(lhs: .nullable, rhs: .nonNull))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .nonNull, rhs: .nullable))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .platformType, rhs: .nonNull))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .nonNull, rhs: .platformType))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .nullable, rhs: .nullable))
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
        #expect(scalar?.call(NullabilitySubtypeInput(lhs: 0, rhs: 1))?.tag == 1)
        #expect(scalar?.call(NullabilitySubtypeInput(lhs: 1, rhs: 0))?.tag == 0)
    }

}

private extension LeanNullabilitySubtypePlanner {
    static func fallback(lhs: Tag, rhs: Tag) -> Bool {
        if lhs == rhs { return true }
        if lhs == .nonNull, rhs == .nullable { return true }
        if lhs == .platformType { return true }
        if rhs == .platformType { return true }
        return false
    }
}

@Suite("Subtype decomposition planner")
struct SubtypeDecompositionPlannerTests {
    private typealias Shape = LeanSubtypeDecompositionPlanner.SubtypeShape
    private typealias Decomposition = LeanSubtypeDecompositionPlanner.Decomposition

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        func fallback(rightIsNullable: Bool, shape: Shape) -> Decomposition {
            switch shape {
            case .typeParamNonNull:
                return rightIsNullable ? .subtypeToVar : .varToVar
            case .nothingNullable:
                return rightIsNullable ? .nothingToVar : .subtypeToVar
            case .typeParamOther, .other:
                return rightIsNullable ? .nonNullSubtypeToVar : .subtypeToVar
            }
        }
        for nullable in [false, true] {
            for shapeRaw: UInt64 in 0..<4 {
                let shape = Shape(rawValue: shapeRaw) ?? .other
                let lean = LeanSubtypeDecompositionPlanner.decide(rightIsNullable: nullable, shape: shape)
                #expect(lean == fallback(rightIsNullable: nullable, shape: shape),
                        "nullable \(nullable) shape \(shapeRaw)")
            }
        }
    }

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
        #expect(scalar?.call(SubtypeDecompositionInput(rightIsNullable: 0, shape: 0))?.tag == 0)
    }

}

@Suite("Lub nullability planner")
struct LubNullabilityPlannerTests {
    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for anyMarked in [false, true] {
            for anyCapable in [false, true] {
                for baseCapable in [false, true] {
                    let lean = LeanLubNullabilityPlanner.shouldWrap(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable)
                    let legacy = LeanLubNullabilityPlanner.fallback(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable)
                    #expect(lean == legacy, "\(anyMarked) \(anyCapable) \(baseCapable)")
                }
            }
        }
    }

    @Test("Marked inputs always wrap; capability-only inputs defer to the base")
    func structuralProperties() {
        #expect(!LeanLubNullabilityPlanner.shouldWrap(anyMarked: false, anyCapable: false, baseCapable: false))
        #expect(LeanLubNullabilityPlanner.shouldWrap(anyMarked: true, anyCapable: false, baseCapable: true))
        #expect(!LeanLubNullabilityPlanner.shouldWrap(anyMarked: false, anyCapable: true, baseCapable: true))
        #expect(LeanLubNullabilityPlanner.shouldWrap(anyMarked: false, anyCapable: true, baseCapable: false))
    }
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
        #expect(scalar?.call(LubNullabilityInput(anyMarked: 0, anyCapable: 0, baseCapable: 0))?.tag == 0)
        #expect(scalar?.call(LubNullabilityInput(anyMarked: 1, anyCapable: 0, baseCapable: 0))?.tag == 1)
    }

}

private extension LeanLubNullabilityPlanner {
    static func fallback(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        if !anyMarked && !anyCapable { return false }
        if !anyMarked && baseCapable { return false }
        return true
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
    private typealias Result = LeanGlbPlanner.Result

    private func fallback(
        isEmpty: Bool, allEqual: Bool, containsNothing: Bool,
        containsNullableNothing: Bool, nullableNothingSubsumesAll: Bool
    ) -> Result {
        if isEmpty { return .errorType }
        if allEqual { return .singleType }
        if containsNothing {
            if containsNullableNothing && nullableNothingSubsumesAll { return .nullableNothing }
            return .nothing
        }
        return .intersection
    }

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for isEmpty in [false, true] {
            for allEqual in [false, true] {
                for containsNothing in [false, true] {
                    for containsNullableNothing in [false, true] {
                        for subsumes in [false, true] {
                            let lean = LeanGlbPlanner.decide(
                                isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing,
                                containsNullableNothing: containsNullableNothing,
                                nullableNothingSubsumesAll: subsumes
                            )
                            let legacy = fallback(
                                isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing,
                                containsNullableNothing: containsNullableNothing,
                                nullableNothingSubsumesAll: subsumes
                            )
                            #expect(lean == legacy, "\(isEmpty) \(allEqual) \(containsNothing) \(containsNullableNothing) \(subsumes)")
                        }
                    }
                }
            }
        }
    }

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
        let input = GlbDecisionInput(isEmpty: 0, allEqual: 0, containsNothing: 0, containsNullableNothing: 0, nullableNothingSubsumesAll: 0)
        #expect(scalar?.call(input)?.tag == 4)
        let single = GlbDecisionInput(isEmpty: 0, allEqual: 1, containsNothing: 0, containsNullableNothing: 0, nullableNothingSubsumesAll: 0)
        #expect(scalar?.call(single)?.tag == 1)
    }

}

@Suite("Capture variance composition planner")
struct CaptureVariancePlannerTests {
    private typealias Variance = LeanCaptureVariancePlanner.Variance

    @Test("Authoritative composition matches fallback on every pair")
    func parityWithFallback() {
        func fallback(_ outer: Variance, with inner: Variance) -> Variance {
            if outer == .invariant || inner == .invariant { return .invariant }
            return outer == inner ? .out : .in
        }
        for outerRaw: UInt64 in 0..<3 {
            for innerRaw: UInt64 in 0..<3 {
                let outer = Variance(rawValue: outerRaw) ?? .invariant
                let inner = Variance(rawValue: innerRaw) ?? .invariant
                #expect(LeanCaptureVariancePlanner.compose(outer, with: inner) == fallback(outer, with: inner),
                        "\(outerRaw) \(innerRaw)")
            }
        }
    }

    @Test("Composition algebra: commutativity, associativity, double-flip involution")
    func algebraicProperties() {
        let all: [Variance] = [.invariant, .out, .in]
        for a in all {
            for b in all {
                #expect(LeanCaptureVariancePlanner.compose(a, with: b) == LeanCaptureVariancePlanner.compose(b, with: a))
                for c in all {
                    #expect(
                        LeanCaptureVariancePlanner.compose(LeanCaptureVariancePlanner.compose(a, with: b), with: c)
                            == LeanCaptureVariancePlanner.compose(a, with: LeanCaptureVariancePlanner.compose(b, with: c))
                    )
                }
            }
            #expect(LeanCaptureVariancePlanner.compose(.in, with: LeanCaptureVariancePlanner.compose(.in, with: a)) == a)
        }
    }

    @Test("Generated binding matches the legacy decoder on all 16 tag patterns")
    func legacyDecoderPatterns() throws {
        func legacyDecode(_ tag: UInt8) -> UInt8 { tag == 1 || tag == 2 ? tag : 0 }
        func legacyCompose(_ outer: UInt8, _ inner: UInt8) -> UInt8 {
            let o = legacyDecode(outer), i = legacyDecode(inner)
            if o == 0 || i == 0 { return 0 }
            return o == i ? 1 : 2
        }
        for outer: UInt8 in 0 ..< 4 {
            for inner: UInt8 in 0 ..< 4 {
                let direct = try #require(
                    LeanParser.captureVarianceComposition(outer: outer, inner: inner),
                    "generated binding unavailable for \(outer)/\(inner)"
                )
                #expect(direct == legacyCompose(outer, inner), "\(outer)/\(inner)")
            }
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
        let expectations: [(UInt8, UInt8, UInt8)] = [
            (1, 1, 1), (1, 2, 2), (2, 1, 2), (2, 2, 1),
            (0, 1, 0), (1, 0, 0), (0, 0, 0), (2, 0, 0), (0, 2, 0)
        ]
        for (outer, inner, expected) in expectations {
            let result = scalar.call(CaptureVarianceInput(outer: outer, inner: inner))
            #expect(result?.tag == expected, "\(outer)/\(inner)")
        }
    }
}

@Suite("Projection subtype planner")
struct ProjectionSubtypePlannerTests {
    private typealias Kind = LeanProjectionSubtypePlanner.Kind

    @Test("Authoritative decision matches fallback on the full product")
    func parityWithFallback() {
        let kinds: [Kind] = [.invariant, .out, .in, .star, .invalid]
        for lhs in kinds {
            for rhs in kinds {
                for forward in [false, true] {
                    for backward in [false, true] {
                        let lean = LeanProjectionSubtypePlanner.accepted(lhs: lhs, rhs: rhs, forward: forward, backward: backward)
                        let legacy = LeanProjectionSubtypePlanner.fallback(lhs: lhs, rhs: rhs, forward: forward, backward: backward)
                        #expect(lean == legacy, "\(lhs) \(rhs) \(forward) \(backward)")
                    }
                }
            }
        }
    }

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
        #expect(scalar?.call(ProjectionSubtypeInput(lhs: 0, rhs: 0, oracleForward: 1, oracleBackward: 1))?.tag == 1)
        #expect(scalar?.call(ProjectionSubtypeInput(lhs: 0, rhs: 0, oracleForward: 0, oracleBackward: 1))?.tag == 0)
    }

}

private extension LeanProjectionSubtypePlanner {
    static func fallback(lhs: Kind, rhs: Kind, forward: Bool, backward: Bool) -> Bool {
        if rhs == .star { return lhs != .invalid }
        if rhs == .invalid { return false }
        if lhs == .star || lhs == .invalid { return false }
        switch (lhs, rhs) {
        case (.invariant, .invariant): return forward && backward
        case (.invariant, .out): return forward
        case (.invariant, .in): return backward
        case (.out, .out): return forward
        case (.in, .in): return backward
        default: return false
        }
    }
}

@Suite
struct ProjectionCompositionTests {
    @Test
    func matchesPreviousSwiftCompositionForEveryPair() throws {
        _ = try #require(LeanParser.projectionCompositionTable())
        let types = TypeSystem()
        let int = types.make(.primitive(.int, .nonNull))
        let any = types.nullableAnyType
        let useSites: [TypeArg] = [.invariant(int), .out(any), .in(int), .star]
        let expectedRows: [(TypeVariance, [TypeSystem.Projection])] = [
            (.invariant, [.invariant(int), .out(any), .in(int), .star]),
            (.out, [.out(int), .out(any), .invalid, .star]),
            (.in, [.in(int), .invalid, .in(int), .star]),
        ]

        for (declaration, expected) in expectedRows {
            for (useSite, projection) in zip(useSites, expected) {
                #expect(types.composedProjection(declarationVariance: declaration, useSite: useSite) == projection)
            }
        }
    }
}
