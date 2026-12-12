#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// KUU-3953: kotlinc K2's position-specific type-mismatch diagnostic names
// (verified against kotlinc 2.4.20) must suppress the dedicated KSwiftK
// diagnostic emitted at the matching position. Each name maps to a dedicated
// internal code, never to the generic KSWIFTK-TYPE-0001 / KSWIFTK-SEMA-0002
// codes, so an upstream name cannot silence unrelated failures.
@Suite
struct TypeMismatchSuppressionTests {
    private func context(
        for source: String,
        expecting expected: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        try semaContext(from: [source], expecting: expected, includeStdlib: true)
    }

    // MARK: - INCOMPATIBLE_TYPES -> KSWIFTK-SEMA-0466

    @Test func whenBranchMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            fun f(x: Int): Int = when (x) {
                "s" -> 1
                else -> 2
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0466", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0466", in: ctx)
    }

    @Test func incompatibleTypesSuppressesWhenBranchMismatch() throws {
        let ctx = try context(for: """
            @Suppress("INCOMPATIBLE_TYPES")
            fun f(x: Int): Int = when (x) {
                "s" -> 1
                else -> 2
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0466", in: ctx)
    }

    @Test func conditionTypeMismatchDoesNotSuppressWhenBranchMismatch() throws {
        // kotlinc keeps INCOMPATIBLE_TYPES and CONDITION_TYPE_MISMATCH as
        // separate diagnostics: the wrong name must not hide the error.
        let ctx = try context(for: """
            @Suppress("CONDITION_TYPE_MISMATCH")
            fun f(x: Int): Int = when (x) {
                "s" -> 1
                else -> 2
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0466", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0466", in: ctx)
    }

    // MARK: - INITIALIZER_TYPE_MISMATCH -> KSWIFTK-SEMA-0468

    @Test func initializerMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            val x: Int = "s"
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0468", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0468", in: ctx)
    }

    @Test func initializerTypeMismatchSuppressesInitializerError() throws {
        let ctx = try context(for: """
            @Suppress("INITIALIZER_TYPE_MISMATCH")
            val x: Int = "s"
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0468", in: ctx)
    }

    @Test func initializerTypeMismatchSuppressesObjectLiteralProperty() throws {
        // An anonymous object's property initializer is an initializer
        // position upstream.
        let ctx = try context(for: """
            @Suppress("INITIALIZER_TYPE_MISMATCH")
            fun obj() = object { val p: Int = "x" }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0468", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    // MARK: - ARGUMENT_TYPE_MISMATCH -> KSWIFTK-SEMA-0473

    @Test func argumentMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            fun g(i: Int) = i
            fun h() = g("s")
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
    }

    @Test func argumentTypeMismatchSuppressesArgumentError() throws {
        let ctx = try context(for: """
            fun g(i: Int) = i
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun h() = g("s")
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
    }

    @Test func argumentTypeMismatchSuppressesMultiCandidateMismatch() throws {
        // kotlinc reports ARGUMENT_TYPE_MISMATCH even when several overloads
        // were evaluated, as long as the failure is an argument type
        // mismatch (verified against kotlinc 2.4.20).
        let ctx = try context(for: """
            fun m(i: Int) = i
            fun m(s: String, b: Boolean) = s
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun call() = m(1.5)
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }

    @Test func argumentTypeMismatchDoesNotSuppressNoneApplicable() throws {
        // When every candidate fails before the arguments type-check (arity,
        // unknown named parameters) kotlinc reports NONE_APPLICABLE, not
        // ARGUMENT_TYPE_MISMATCH — the alias must not silence the generic
        // overload-resolution failure.
        let ctx = try context(for: """
            fun m(i: Int) = i
            fun m(s: String, b: Boolean) = s
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun call() = m(1, "x", true)
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
    }

    @Test func argumentTypeMismatchDoesNotSuppressOperatorNoneApplicable() throws {
        // Operator-syntax calls keep the generic overload diagnostic when
        // several operator candidates are inapplicable — kotlinc reports
        // NONE_APPLICABLE there, not ARGUMENT_TYPE_MISMATCH.
        let ctx = try context(for: """
            class Foo
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun probe() = 1 + Foo()
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
    }

    // KUU-4128: the range infix calls (`downTo`, `..`, `..<`, `step`) offer
    // several bundled overloads, but kotlinc reports ARGUMENT_TYPE_MISMATCH
    // when none fits — the operator-convention collapse to NONE_APPLICABLE
    // covers only true operators (`+`, `in`, `a[i]`, ...). A single-overload
    // call already emitted KSWIFTK-SEMA-0473; multi-overload calls must not
    // lose it.
    @Test(arguments: [
        "fun f() { for (i in 10 downTo \"x\") {} }",
        "fun f() { println(1L..\"x\") }",
        "fun f() { println(1..<\"x\") }",
        "fun f() { println((1..10) step \"x\") }",
        "fun f() { println(1 until \"x\") }",
    ])
    func multiOverloadRangeInfixEmitsArgumentMismatch(source: String) throws {
        let ctx = try context(for: source, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }

    @Test func validRangeInfixCallsEmitNoError() throws {
        // Acceptance guard: the diagnostic change must not reject valid range
        // infix calls (KUU-4128).
        let ctx = try context(for: """
            fun f() {
                for (i in 10 downTo 1) {}
                val a = 1L..5L
                val b = 1..<10
                val c = (1..10) step 2
                val d = 1 until 10
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }

    @Test func argumentTypeMismatchSuppressesVarargMismatch() throws {
        // A lone non-array argument to a vararg parameter is an argument
        // type mismatch in kotlinc.
        let ctx = try context(for: """
            fun v(vararg xs: Int) = xs.size
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun call() = v("s")
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }

    @Test func argumentTypeMismatchSuppressesCallableValueInvoke() throws {
        // Calling a function value with a mismatched argument is an argument
        // type mismatch in kotlinc (f("bad") for f: (Int) -> Int).
        let ctx = try context(for: """
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun call(f: (Int) -> Int) = f("s")
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test func argumentTypeMismatchSuppressesArrayConstructorSize() throws {
        // The size argument of an array constructor is an ordinary argument
        // position upstream.
        let ctx = try context(for: """
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun a() = IntArray("s")
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test func argumentTypeMismatchSuppressesIndexedAccess() throws {
        // `a[i]` desugars to `get(i)`/`set(i, v)` — the index is an argument.
        let ctx = try context(for: """
            @Suppress("ARGUMENT_TYPE_MISMATCH")
            fun idx(a: IntArray) = a["s"]
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }

    // MARK: - RETURN_TYPE_MISMATCH -> KSWIFTK-SEMA-0469

    @Test func returnMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            fun r(): Int = "s"
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0469", in: ctx)
    }

    @Test func returnTypeMismatchSuppressesReturnError() throws {
        let ctx = try context(for: """
            @Suppress("RETURN_TYPE_MISMATCH")
            fun r(): Int = "s"
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0469", in: ctx)
    }

    @Test func returnTypeMismatchSuppressesLambdaBodyMismatch() throws {
        // A lambda body's last expression is its return: kotlinc reports
        // RETURN_TYPE_MISMATCH for `()->Int = { "x" }`.
        let ctx = try context(for: """
            fun pass(f: () -> Int) {}
            @Suppress("RETURN_TYPE_MISMATCH")
            fun use() = pass({ "x" })
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0469", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    // MARK: - CONDITION_TYPE_MISMATCH -> KSWIFTK-SEMA-0467 / KSWIFTK-SEMA-0032

    @Test func ifConditionMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            fun c() {
                if ("s") {}
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0467", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0467", in: ctx)
    }

    @Test func conditionTypeMismatchSuppressesIfCondition() throws {
        let ctx = try context(for: """
            @Suppress("CONDITION_TYPE_MISMATCH")
            fun c() {
                if ("s") {}
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0467", in: ctx)
    }

    @Test func conditionTypeMismatchSuppressesWhileCondition() throws {
        let ctx = try context(for: """
            @Suppress("CONDITION_TYPE_MISMATCH")
            fun c() {
                while ("s") {}
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0467", in: ctx)
    }

    @Test func conditionTypeMismatchSuppressesSubjectlessWhenBranch() throws {
        // Subjectless-when branch conditions predate this change and keep
        // their dedicated code; the upstream name covers both codes.
        let ctx = try context(for: """
            @Suppress("CONDITION_TYPE_MISMATCH")
            fun w(x: Int) = when {
                "s" -> 1
                else -> 2
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0032", in: ctx)
    }

    // MARK: - ASSIGNMENT_TYPE_MISMATCH -> KSWIFTK-SEMA-0470

    @Test func assignmentMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            fun a() {
                var x: Int = 0
                x = "s"
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0470", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0470", in: ctx)
    }

    @Test func assignmentTypeMismatchSuppressesAssignmentError() throws {
        let ctx = try context(for: """
            @Suppress("ASSIGNMENT_TYPE_MISMATCH")
            fun a() {
                var x: Int = 0
                x = "s"
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0470", in: ctx)
    }

    // MARK: - EQUALITY_NOT_APPLICABLE -> KSWIFTK-SEMA-0471

    @Test func equalityMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            fun e(x: Int) = x == "s"
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0471", in: ctx)
    }

    @Test func equalityNotApplicableSuppressesEqualityError() throws {
        let ctx = try context(for: """
            @Suppress("EQUALITY_NOT_APPLICABLE")
            fun e(x: Int) = x == "s"
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0471", in: ctx)
    }

    // MARK: - FORBIDDEN_IDENTITY_EQUALS -> KSWIFTK-SEMA-0472

    @Test func identityMismatchEmitsDedicatedCode() throws {
        let ctx = try context(for: """
            fun i(x: Int) = x === "s"
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0472", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0472", in: ctx)
    }

    @Test func forbiddenIdentityEqualsSuppressesIdentityError() throws {
        let ctx = try context(for: """
            @Suppress("FORBIDDEN_IDENTITY_EQUALS")
            fun i(x: Int) = x === "s"
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0472", in: ctx)
    }
}

@Suite
struct TypeNameCompanionInvokeResolutionTests {
    private func context(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func expectSelectedCall(
        source: String,
        kind: SymbolKind,
        owner: [String],
        callName: String = "Box"
    ) throws -> (CompilationContext, ExprID) {
        let ctx = context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .call(calleeExprID, _, _, _) = expr,
                  let calleeExpr = ast.arena.expr(calleeExprID),
                  case let .nameRef(calleeName, _) = calleeExpr
            else {
                return nil
            }
            return ctx.interner.resolve(calleeName) == callName ? exprID : nil
        }
        let call = try #require(calls.last)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        let chosenOwner = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))

        #expect(chosen.kind == kind)
        #expect(sema.symbols.symbol(chosenOwner)?.fqName.map(ctx.interner.resolve) == owner)
        return (ctx, call)
    }

    @Test func genericInterfaceTypeNameCallUsesCompanionInvoke() throws {
        let (ctx, call) = try expectSelectedCall(source: """
        interface Box<T> {
            val value: T
            companion object {
                operator fun <T> invoke(value: T): Box<T> = Impl(value)
            }
        }
        class Payload
        class Impl<T>(override val value: T) : Box<T>
        fun make(): Box<Payload> = Box(Payload())
        """, kind: .function, owner: ["Box", "Companion"])

        let sema = try #require(ctx.sema)
        let boxSymbol = try #require(ctx.symbol("Box"))
        let payloadSymbol = try #require(ctx.symbol("Payload"))
        let payloadType = sema.types.make(.classType(ClassType(
            classSymbol: payloadSymbol,
            args: [],
            nullability: .nonNull
        )))
        let expectedType = sema.types.make(.classType(ClassType(
            classSymbol: boxSymbol,
            args: [.invariant(payloadType)],
            nullability: .nonNull
        )))
        #expect(sema.bindings.exprType(for: call) == expectedType)
        #expect(sema.bindings.isInvokeOperatorCall(call))
    }

    @Test func classNameCallFallsBackWhenConstructorIsInapplicable() throws {
        _ = try expectSelectedCall(source: """
        class Number
        class Text
        class Box(val value: Number) {
            companion object { operator fun invoke(value: Text): Box = Box(Number()) }
        }
        fun make(): Box = Box(Text())
        """, kind: .function, owner: ["Box", "Companion"])
    }

    @Test func applicableConstructorHasPriorityOverCompanionInvoke() throws {
        let (ctx, call) = try expectSelectedCall(source: """
        class Payload
        class Box(val value: Payload) {
            companion object { operator fun invoke(value: Payload): Box = Box(value) }
        }
        fun make(): Box = Box(Payload())
        """, kind: .constructor, owner: ["Box"])

        let sema = try #require(ctx.sema)
        #expect(!sema.bindings.isInvokeOperatorCall(call))
    }

    @Test func privateConstructorDoesNotHideCompanionInvoke() throws {
        _ = try expectSelectedCall(source: """
        class Payload
        class Box private constructor(val value: Payload) {
            companion object { operator fun invoke(value: Payload): Box = Box(value) }
        }
        fun make(): Box = Box(Payload())
        """, kind: .function, owner: ["Box", "Companion"])
    }

    @Test func ambiguousCompanionInvokeOverloadsStayAmbiguous() throws {
        let ctx = context("""
        interface Left
        interface Right
        class Both : Left, Right
        class Product
        interface Box {
            companion object {
                operator fun invoke(value: Left): Product = Product()
                operator fun invoke(value: Right): Product = Product()
            }
        }
        fun make(): Product = Box(Both())
        """)

        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1, "Expected overload ambiguity: \(errors)")
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0023" }, "Expected invoke candidates, got: \(errors)")
    }
}
#endif
