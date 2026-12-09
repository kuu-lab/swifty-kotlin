@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite("Method type parameter bounds")
struct MethodTypeParameterBoundsTests {
    @Test func mergesSignatureAndSymbolTableBoundsInBinderOrder() {
        let types = TypeSystem()
        let table = SymbolTable()
        types.symbolTable = table
        let binders = (0..<4).map { SymbolID(rawValue: Int32($0)) }
        let first = TypeID(rawValue: 100)
        let second = TypeID(rawValue: 101)
        let third = TypeID(rawValue: 102)
        table.setTypeParameterUpperBounds([first], for: binders[0])
        table.setTypeParameterUpperBounds([third, second, .invalid], for: binders[1])
        table.setTypeParameterUpperBounds([second, first], for: binders[2])
        let signature = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: binders,
            typeParameterUpperBoundsList: [[third], [second, first, second]],
            classTypeParameterCount: 1
        )
        let bounds = methodTypeParameterBounds(signature, types: types)
        #expect(bounds == [[second, first, second, third, .invalid], [second, first], [types.nullableAnyType]])
    }

    @Test func handlesMissingSymbolTableAndClassOnlySignatures() {
        let types = TypeSystem()
        let method = SymbolID(rawValue: 0)
        let bound = TypeID(rawValue: 100)
        let withoutTable = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: [method, SymbolID(rawValue: 1)],
            typeParameterUpperBounds: [bound]
        )
        #expect(methodTypeParameterBounds(withoutTable, types: types) == [[bound], [types.nullableAnyType]])
        let onlyClass = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: [method],
            typeParameterUpperBoundsList: [[bound]],
            classTypeParameterCount: 1
        )
        #expect(methodTypeParameterBounds(onlyClass, types: types).isEmpty)
    }

    @Test func preservesRepeatedStoredBoundsAbsentFromDeclarations() throws {
        let result = try #require(LeanParser.runScan(MethodTypeParameterBoundsInput(
            words: [2, 4, 9, 9, 4, 9, 4, 7],
            binderCount: 1,
            classBinderCount: 0,
            defaultBound: 0
        )))
        #expect(result.valid)
        #expect(result.bounds == [5, 9, 9, 4, 4, 7])
    }

    @Test func rejectsTruncatedAndTrailingBinderWords() throws {
        for words: [UInt64] in [[0, 2, 5], [0, 0, 5], [UInt64.max, 0]] {
            let result = try #require(LeanParser.runScan(MethodTypeParameterBoundsInput(
                words: words,
                binderCount: 1,
                classBinderCount: 0,
                defaultBound: 0
            )))
            #expect(!result.valid)
            #expect(result.bounds.isEmpty)
        }
    }
}

@Suite("Method upper bound set planner")
struct MethodUpperBoundSetPlannerTests {
    @Test("Authoritative matching matches fallback on deterministic random inputs")
    func parityWithFallback() {
        var state: UInt64 = 0xBEEF
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<150 {
            let binderCount = Int(next() % 3)
            var source: [[UInt64]] = []
            var target: [[UInt64]] = []
            var pairs: [(UInt64, UInt64)] = []
            for _ in 0..<binderCount {
                let lc = Int(next() % 4)
                let rc = Int(next() % 4)
                let left = (0..<lc).map { _ in next() % 4 }
                let right = (0..<rc).map { _ in next() % 4 }
                source.append(left)
                target.append(right)
            }
            let flat = (source + target).flatMap { $0 }
            for a in flat {
                for b in flat where next() % 3 == 0 {
                    pairs.append((a, b))
                }
            }
            let lean = LeanMethodUpperBoundSetPlanner.matchSets(source, target, equivalentPairs: pairs)
            let legacy = LeanMethodUpperBoundSetPlanner.fallback(source, target, equivalentPairs: pairs)
            #expect(lean == legacy, "source \(source) target \(target)")
        }
    }

    @Test("Matching is symmetric, reflexive with reflexive oracle, and duplicate-insensitive")
    func structuralProperties() {
        let reflexive: [(UInt64, UInt64)] = [(1, 1), (2, 2), (3, 3)]
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 2]], [[1, 2]], equivalentPairs: reflexive))
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 2]], [[2, 1]], equivalentPairs: reflexive))
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 1, 2]], [[1, 2]], equivalentPairs: reflexive))
        #expect(!LeanMethodUpperBoundSetPlanner.matchSets([[1, 3]], [[1, 2]], equivalentPairs: reflexive))
        let cross: [(UInt64, UInt64)] = [(1, 9), (9, 1), (2, 2)]
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 2]], [[9, 2]], equivalentPairs: cross))
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[9, 2]], [[1, 2]], equivalentPairs: cross))
        #expect(!LeanMethodUpperBoundSetPlanner.matchSets([[1]], [[1]], equivalentPairs: []))
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // symmetric oracle (5,7),(7,5), one binder [5] vs [7] -> match
        let input = MethodUpperBoundSetsInput(words: [2, 5, 7, 7, 5, 1, 1, 5, 1, 7])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.matched == 1)
        // mismatched sets -> no match
        let noMatch = MethodUpperBoundSetsInput(words: [2, 5, 7, 7, 5, 1, 1, 5, 1, 9])
        #expect(LeanParser.runScan(noMatch)?.matched == 0)
        // malformed trailing cursor -> invalid
        let malformed = MethodUpperBoundSetsInput(words: [0, 2, 1, 5, 1, 5])
        #expect(LeanParser.runScan(malformed)?.valid == 0)
    }

}

private extension LeanMethodUpperBoundSetPlanner {
    static func fallback(
        _ source: [[UInt64]],
        _ target: [[UInt64]],
        equivalentPairs: [(UInt64, UInt64)]
    ) -> Bool {
        guard source.count == target.count else { return false }
        func eq(_ a: UInt64, _ b: UInt64) -> Bool {
            equivalentPairs.contains { $0.0 == a && $0.1 == b }
        }
        func containment(_ l: [UInt64], _ r: [UInt64]) -> Bool {
            l.allSatisfy { b in r.contains { eq(b, $0) } }
        }
        return zip(source, target).allSatisfy { l, r in
            containment(l, r) && containment(r, l)
        }
    }
}

@Suite
struct KUU4735DependentBoundInferenceTests {
    @Test func nullableDestinationConstrainsDependentTypeParameterBeforeLambda() throws {
        let ctx = try semaContext(from: """
        interface Box<T>
        class BoxImpl<T> : Box<T>
        fun <R, M : Box<R>> foldLike(destination: M, initialValue: R, operation: (R) -> R): M = destination
        fun main() {
            val nullable: Box<Int?> = BoxImpl()
            foldLike(nullable, 7) { accumulator -> (accumulator ?: 50) + 1 }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let foldLike = try #require(ctx.symbol("foldLike"))
        let binding = try #require(sema.bindings.callBindings.values.first { $0.chosenCallee == foldLike })
        let inferredValueType = try #require(binding.substitutedTypeArguments.first)
        #expect(inferredValueType == sema.types.makeNullable(sema.types.intType))
    }

    @Test func upperOnlyOwnerDoesNotWidenDependentLambdaInput() throws {
        let ctx = try semaContext(from: """
        interface Source<out T>
        interface Sink<in T>
        class SString : Source<String>
        class SAny : Source<Any>
        fun choose(value: String): Source<String> = SString()
        fun choose(value: Any): Source<Any> = SAny()
        fun <R, M : Source<R>> build(sink: Sink<M>, seed: R, make: (R) -> M): M = make(seed)
        fun main(sink: Sink<Source<Any>>) {
            val result: Source<String> = build(sink, "seed") { choose(it) }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let build = try #require(ctx.symbol("build"))
        let binding = try #require(sema.bindings.callBindings.values.first { $0.chosenCallee == build })
        let inferredValueType = try #require(binding.substitutedTypeArguments.first)
        #expect(inferredValueType == sema.types.stringType)
    }
}

@Suite
struct DiscardedDependentTypeArgumentTests {
    @Test
    func acceptsExplicitDependentTypeArgumentsWhenResultIsDiscarded() throws {
        let ctx = try semaContext(from: """
        fun <U : Any, T : U> dependent(value: Any?): T = value as T
        fun main() {
            try { dependent<Any, String>(null); "NO_THROW" }
            catch (e: NullPointerException) { "NPE" }
        }
        """)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func stillRejectsExplicitDependentTypeArgumentsThatViolateBounds() throws {
        let ctx = try semaContext(from: """
        fun <U : Any, T : U> dependent(value: Any?): T = value as T
        fun main() { dependent<String, Any>(null) }
        """, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.hasError, "Expected the invalid dependent bound to be rejected.")
    }
}

@Suite
struct MultipleBoundCovariantMemberResolutionTests {
    @Test func covariantReturnSelectionUsesEveryTypeParameterBound() throws {
        let ctx = try semaContext(from: """
        interface A {
            fun foo(): Any?
            fun bar(): String
        }
        interface B { fun foo(): String }
        class Both : A, B {
            override fun foo() = "OK"
            override fun bar() = "ok"
        }
        fun <T> useAB(x: T): String where T : A, T : B =
            if (x.foo().length != 2 || x.foo() != "OK" || x.bar() != "ok") "FAIL" else "OK"
        fun <T> useBA(x: T): String where T : B, T : A =
            if (x.foo().length != 2 || x.foo() != "OK" || x.bar() != "ok") "FAIL" else "OK"
        fun <T : B> useOneBound(x: T): String = x.foo()

        interface StringChoice { fun choose(value: String?): String }
        interface IntChoice { fun choose(value: Int?): Int }
        fun <T> ambiguousChoice(x: T): Any? where T : StringChoice, T : IntChoice = x.choose(null)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)])

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "Expected only the intentionally ambiguous overload, got: \(errors)")
        #expect(
            errors.first?.code == "KSWIFTK-SEMA-0003",
            "Expected ambiguous overload diagnostic, got: \(errors)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let fooCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .memberCall(_, name, _, _, _) = expr,
                  name == ctx.interner.intern("foo")
            else {
                return nil
            }
            return exprID
        }
        #expect(fooCalls.count == 5)
        for call in fooCalls {
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee != nil)
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        }
    }
}

@Suite("Sema.MangledTypeParameterIDsLeanMigration")
struct MangledTypeParameterIDsLeanMigrationTests {
    @Test
    func canonicalizationPreservesRequiredSpellings() {
        let examples = [
            ("", ""),
            ("T", "T"),
            ("T-", "T-"),
            ("T0", "T0"),
            ("T1/T2/T1", "T0/T1/T0"),
            ("T-2,T2,T-2", "T0,T1,T0"),
            ("T01,T1,T01", "T0,T1,T0"),
            ("T00000000000000000000001/T1", "T0/T1"),
            ("name9T12xT12", "name9T0xT0"),
            ("plain9name", "plain9name"),
            ("TT7", "TT0"),
            ("abcT7defT7ghi", "abcT0defT0ghi"),
            ("T9,T-3,T01,T9", "T0,T1,T2,T0"),
            ("T-0,T0,T-00", "T0,T1,T2"),
            ("xT1yT2zT1", "xT0yT1zT0"),
            ("αT7βT7", "αT0βT0"),
            ("e\u{301}T-2éT-2型T９", "e\u{301}T0éT0型T９"),
            ("RLkotlinx.coroutines.CancellableContinuation<T22804>;", "RLkotlinx.coroutines.CancellableContinuation<T0>;"),
        ]
        for (input, expected) in examples {
            #expect(Array(canonicalizeMangledTypeParameterIDs(input).utf8) == Array(expected.utf8), "\(input)")
        }
    }

    @Test
    func longSignatureCanGrowBeyondScanSlack() {
        let firstIDs = (10 ..< 22).map { "T\($0)," }.joined()
        let canonicalFirstIDs = (0 ..< 12).map { "T\($0)," }.joined()
        let signature = "L型;<" + firstIDs + String(repeating: "T9,", count: 2_048) + "T-1>"
        let expected = "L型;<" + canonicalFirstIDs + String(repeating: "T12,", count: 2_048) + "T13>"

        #expect(Array(canonicalizeMangledTypeParameterIDs(signature).utf8) == Array(expected.utf8))
    }

    @Test
    func canonicalizationIsOrderPreservingAndIdempotent() {
        let input = "prefixT9middleT-3tailT01endT9suffix"
        let once = canonicalizeMangledTypeParameterIDs(input)
        #expect(once == "prefixT0middleT1tailT2endT0suffix")
        #expect(canonicalizeMangledTypeParameterIDs(once) == once)
    }

    @Test
    func rebasedLibrarySignaturesMatchAndDistinctOverloadsDoNot() {
        let metadata = "F2<RLkotlinx.coroutines.CancellableContinuation<T22804>;,T22813,F3<Lkotlin.Throwable;,T22813,Lkotlin.coroutines.CoroutineContext;,U>,U>"
        let imported = "F2<RLkotlinx.coroutines.CancellableContinuation<T-1022804>;,T-1022813,F3<Lkotlin.Throwable;,T-1022813,Lkotlin.coroutines.CoroutineContext;,U>,U>"
        let other = "F2<RLkotlinx.coroutines.CancellableContinuation<T-1022804>;,T-1022804,Q<F1<Lkotlin.Throwable;,U>>,U>"
        #expect(canonicalizeMangledTypeParameterIDs(metadata) == canonicalizeMangledTypeParameterIDs(imported))
        #expect(canonicalizeMangledTypeParameterIDs(imported) != canonicalizeMangledTypeParameterIDs(other))
    }
}

@Suite("Substitute nullability planner")
struct SubstituteNullabilityPlannerTests {
    private typealias Nullability = LeanSubstituteNullabilityPlanner.ParamNullability

    @Test("Authoritative decision matches fallback on the full input product")
    func parityWithFallback() {
        for hasCapture in [false, true] {
            for hasEntry in [false, true] {
                for nullability in [Nullability.nullable, .platformType, .nonNull] {
                    for concreteNullable in [false, true] {
                        let lean = LeanSubstituteNullabilityPlanner.decide(
                            hasCapture: hasCapture, hasEntry: hasEntry,
                            nullability: nullability, concreteNullable: concreteNullable
                        )
                        let legacy = LeanSubstituteNullabilityPlanner.fallback(
                            hasCapture: hasCapture, hasEntry: hasEntry,
                            nullability: nullability, concreteNullable: concreteNullable
                        )
                        #expect(lean == legacy, "\(hasCapture) \(hasEntry) \(nullability) \(concreteNullable)")
                    }
                }
            }
        }
    }

    @Test("Unspecified free variables and captures are preserved; the table adjusts per nullability")
    func structuralProperties() {
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: false, nullability: .nonNull, concreteNullable: false) == .original)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: true, hasEntry: true, nullability: .nullable, concreteNullable: false) == .original)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .nullable, concreteNullable: false) == .wrapNullable)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .platformType, concreteNullable: true) == .useConcretePlain)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .platformType, concreteNullable: false) == .adjustToPlatform)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .nonNull, concreteNullable: true) == .useConcreteNonNull)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SubstituteNullabilityScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SubstituteNullabilityScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SubstituteNullabilityScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(SubstituteNullabilityInput(hasCapture: 0, hasEntry: 1, nullability: 0, concreteNullable: 0))?.outcome == 1)
    }

}

private extension LeanSubstituteNullabilityPlanner {
    static func fallback(
        hasCapture: Bool, hasEntry: Bool,
        nullability: ParamNullability, concreteNullable: Bool
    ) -> Outcome {
        guard !hasCapture, hasEntry else { return .original }
        switch nullability {
        case .nullable: return .wrapNullable
        case .platformType: return concreteNullable ? .useConcretePlain : .adjustToPlatform
        case .nonNull: return .useConcreteNonNull
        }
    }
}
