#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

// KUU-3923: kotlinc reports every non-exhaustive `when` error as
// NO_ELSE_IN_WHEN — sealed subjects name the missing branches
// (KSWIFTK-SEMA-0071) while enum/Boolean/subject-less subjects take the
// generic form (KSWIFTK-SEMA-0004). `@Suppress("NO_ELSE_IN_WHEN")` must
// silence both codes. NON_EXHAUSTIVE_WHEN is a distinct warning-level
// upstream diagnostic: kotlinc does not let it suppress the error, so it
// deliberately has no mapping here either.
@Suite
struct WhenExhaustivenessSuppressionTests {
    private func context(
        for source: String,
        expecting expected: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        try semaContext(from: [source], expecting: expected, includeStdlib: true)
    }

    @Test func noElseInWhenSuppressesSealedWhenOnFunction() throws {
        // KUU-3923 MRE shape: sealed subject, statement position.
        let ctx = try context(for: """
            sealed interface A
            interface B : A
            interface C : A

            @Suppress("NO_ELSE_IN_WHEN")
            fun f(x: A) {
                when (x) {
                    is B -> println("b")
                }
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0071", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0004", in: ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected errors: \(errors.map { $0.code + ": " + $0.message })")
    }

    @Test func noElseInWhenSuppressesSealedWhenExpression() throws {
        let ctx = try context(for: """
            sealed interface A
            interface B : A
            interface C : A

            @Suppress("NO_ELSE_IN_WHEN")
            fun f(x: A): Int = when (x) {
                is B -> 1
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0071", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0004", in: ctx)
    }

    @Test func noElseInWhenSuppressesEnumWhen() throws {
        // Non-sealed closed-domain subjects report the generic
        // KSWIFTK-SEMA-0004; upstream still calls it NO_ELSE_IN_WHEN.
        let ctx = try context(for: """
            enum class E { X, Y }

            @Suppress("NO_ELSE_IN_WHEN")
            fun f(e: E): Int = when (e) {
                E.X -> 1
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0004", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0071", in: ctx)
    }

    @Test func noElseInWhenSuppressesSubjectlessWhen() throws {
        let ctx = try context(for: """
            @Suppress("NO_ELSE_IN_WHEN")
            fun f(x: Int): Int = when {
                x > 0 -> 1
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0004", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0071", in: ctx)
    }

    @Test func fileLevelNoElseInWhenSuppressesSealedWhen() throws {
        let ctx = try context(for: """
            @file:Suppress("NO_ELSE_IN_WHEN")

            sealed interface A
            interface B : A
            interface C : A

            fun f(x: A) {
                when (x) {
                    is B -> println("b")
                }
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0071", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0004", in: ctx)
    }

    @Test func suppressionIsScopedToAnnotatedDeclaration() throws {
        // Only `f` is annotated: `g`'s identical non-exhaustive `when` must
        // still be diagnosed.
        let ctx = try context(for: """
            sealed interface A
            interface B : A
            interface C : A

            @Suppress("NO_ELSE_IN_WHEN")
            fun f(x: A) {
                when (x) {
                    is B -> println("b")
                }
            }

            fun g(x: A) {
                when (x) {
                    is B -> println("b")
                }
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0071", atLeast: true)])
        let matching = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0071")
        #expect(matching.count == 1, "Expected exactly one SEMA-0071 (from `g`), got: \(matching)")
    }

    @Test func nonExhaustiveSealedWhenWithoutSuppressionStillErrors() throws {
        let ctx = try context(for: """
            sealed interface A
            interface B : A
            interface C : A

            fun f(x: A) {
                when (x) {
                    is B -> println("b")
                }
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0071", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0071", in: ctx)
    }

    @Test func conditionTypeMismatchSuppressesSubjectlessWhenCondition() throws {
        // kotlinc reports a non-Boolean subject-less `when` condition as
        // CONDITION_TYPE_MISMATCH; ours is KSWIFTK-SEMA-0032.
        let ctx = try context(for: """
            @Suppress("CONDITION_TYPE_MISMATCH")
            fun f(x: Int) {
                when {
                    "s" -> println("s")
                    else -> println("e")
                }
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0032", in: ctx)
    }

    @Test func subjectlessWhenConditionWithoutSuppressionStillErrors() throws {
        let ctx = try context(for: """
            fun f(x: Int) {
                when {
                    "s" -> println("s")
                    else -> println("e")
                }
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0032", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0032", in: ctx)
    }

    @Test func nonExhaustiveWhenNameDoesNotSuppress() throws {
        // kotlinc: NON_EXHAUSTIVE_WHEN is a warning-level name and does not
        // silence the NO_ELSE_IN_WHEN error.
        let ctx = try context(for: """
            sealed interface A
            interface B : A
            interface C : A

            @Suppress("NON_EXHAUSTIVE_WHEN")
            fun f(x: A) {
                when (x) {
                    is B -> println("b")
                }
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0071", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0071", in: ctx)
    }
}

@Suite
struct WhenCoverageLeanTests {

    @Test func testBooleanWhenHotPathCostIncludesLeanBridgeConversion() {
        let (sema, _, types, _) = makeSemaModule()
        let analyzer = DataFlowAnalyzer()
        let subjectType = types.make(.primitive(.boolean, .nonNull))
        let branches = WhenBranchSummary(
            coveredSymbols: [],
            hasElse: false,
            hasTrueCase: true,
            hasFalseCase: true
        )
        // Keep the first and repeated Lean bridge calls in ordinary tests.
        // Opt in to the historical timing sample with KSWIFTK_SEMA_BENCHMARKS=1.
        let benchmarkEnabled = ProcessInfo.processInfo.environment["KSWIFTK_SEMA_BENCHMARKS"] == "1"
        let iterations = benchmarkEnabled ? 30_000 : 2

        var leanPasses = 0
        let leanStart = DispatchTime.now().uptimeNanoseconds
        for _ in 0 ..< iterations {
            if analyzer.isWhenExhaustive(subjectType: subjectType, branches: branches, sema: sema) {
                leanPasses += 1
            }
        }
        let leanElapsed = DispatchTime.now().uptimeNanoseconds - leanStart

        #expect(leanPasses == iterations)
        if benchmarkEnabled {
            let leanPerCall = leanElapsed / UInt64(iterations)
            print("KUU-4812 Boolean when hot path: Lean plus Swift conversion \(leanPerCall) ns/call")
        }
    }
}

@Suite
struct WhenCallableReferenceInvocationTests {
    @Test
    func immediatelyInvokesCallableReferenceSelectedFromWhenBranches() throws {
        let ctx = try semaContext(from: """
        fun decodeValue(value: String): Any {
            return when (value[0]) {
                'F' -> String::toFloat
                'I' -> String::toInt
                else -> throw IllegalArgumentException("x")
            }(value.substring(2))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func overloadedReferencesUseImmediateInvocationArguments() throws {
        let ctx = try semaContext(from: """
        fun parse(value: Int): String = "int"
        fun parse(value: String): String = "string"
        fun other(value: String): String = value
        fun useWhen(): String = (when (true) {
            true -> ::parse
            false -> ::other
        })("42")
        fun useIf(): String = (if (true) ::parse else ::other)("42")
        fun useSmartCast(value: Any): String = (when (value as String) {
            "42" -> ::parse
            else -> ::other
        })(value)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func branchContextPreservesNullableReturnsAndLiteralTypes() throws {
        let ctx = try semaContext(from: """
        fun nullableChoice(value: Int): String? = null
        fun nullableChoice(value: String): String? = value
        fun nullableOther(value: Int): String? = null
        fun narrow(value: Byte): String = "byte"
        fun narrow(value: String): String = value
        fun narrowOther(value: Byte): String = "other"
        fun multi(value: Int): String = "int"
        fun multi(value: String): String = value
        fun anyOther(value: Any): String = "any"
        fun intOther(value: Int): String = "int"
        fun inferredNullable(flag: Boolean): Int {
            val result = (if (flag) ::nullableChoice else ::nullableOther)(1)
            return result?.length ?: 0
        }
        fun narrowLiteral(flag: Boolean): Int {
            val result = (if (flag) ::narrow else ::narrowOther)(127)
            return result.length
        }
        fun multiAnyFirst(flag: Int) = (when (flag) { 0 -> ::multi; 1 -> ::anyOther; else -> ::intOther })(1)
        fun multiIntFirst(flag: Int) = (when (flag) { 0 -> ::multi; 1 -> ::intOther; else -> ::anyOther })(1)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func branchContextDoesNotResolveWithoutCompatibleAnchor() throws {
        let ctx = try semaContext(from: """
        fun maybe(value: Int): String = "int"
        fun maybe(value: String): String = value
        fun fixedAny(value: Any): String = "any"
        fun fixedInt(value: Int): String = "int"
        fun maybeByte(value: Byte): String = "byte"
        fun maybeByte(value: String): String = value
        fun fixedByte(value: Byte): String = "byte"
        fun rejectBothIf(flag: Boolean) = (if (flag) ::maybe else ::maybe)(1)
        fun rejectBothWhen(flag: Boolean) = (when (flag) { true -> ::maybe; false -> ::maybe })(1)
        fun rejectThrow(flag: Boolean) = (if (flag) ::maybe else throw IllegalStateException())(1)
        fun rejectAny(flag: Boolean) = (if (flag) ::maybe else ::fixedAny)(1)
        fun rejectByteOverflow(flag: Boolean) = (if (flag) ::maybeByte else ::fixedByte)(128)
        fun rejectIntVariable(flag: Boolean, value: Int) = (if (flag) ::maybeByte else ::fixedByte)(value)
        fun rejectCondition() = (if (missing) ::maybe else ::fixedInt)(1)
        fun rejectBranch() = (if (true) ::maybe else ::absent)(1)
        fun rejectArgument(flag: Boolean) = (if (flag) ::maybe else ::fixedInt)(missingArg)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        let errorLines = Set(errors.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        })
        for line in 8...16 {
            #expect(errorLines.contains(line), "Missing error on line \(line): \(errors)")
        }
    }

    @Test(arguments: [
        """
        fun parse(value: Int): String = "int"
        fun parse(value: String): String = "string"
        fun test() { val f = ::parse }
        """,
        """
        fun parse(value: String): String = value
        fun parse(value: Int, extra: Int): String = "int"
        fun other(value: String): String = value
        fun test() = (when (true) { true -> ::parse; false -> ::other })(42)
        """,
        """
        fun test() = (if (true) ({ x -> x + 1 }) else ({ x -> x + 2 }))(42)
        """,
    ])
    func stillRejectsInvalidControls(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "Expected an error for: \(source)")
    }
}

extension WhenDataFlowExhaustivenessTests {
    @Test func testEnumEntryConstantLocalIsExhaustive() throws {
        let source = """
        enum class E { A, B }
        fun test() {
            val e = E.A
            when (e) { E.A -> println(1) }
            val x = when (e) { E.A -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testVarWithUnmodifiedConstantIsExhaustive() throws {
        let source = """
        enum class E { A, B }
        fun test() {
            var v = E.A
            val x = when (v) { E.A -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testBooleanConstantLocalStillRequiresFullCaseSet() throws {
        let source = """
        fun test() {
            val b = true
            val x = when (b) { true -> 1 }
            var c = false
            c = true
            val y = when (c) { true -> 1 }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0004", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0004").count == 2, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testNullableSubjectStillRequiresFullCaseSet() throws {
        let source = """
        enum class E { A, B }
        fun test() {
            val e: E? = E.A
            val x = when (e) { E.A -> 1 }
            val n: E? = null
            val y = when (n) { null -> 1 }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0004", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0004").count == 2, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testUnknownSubjectsStillRejected() throws {
        let sources = [
            "enum class E { A, B }\nfun test(e: E) = when (e) { E.A -> 1 }",
            "enum class E { A, B }\nfun test() { val e: E = E.A; val x = when (e) { E.A -> 1 } }",
            "enum class E { A, B }\nfun test() { var v: E = E.A; val x = when (v) { E.A -> 1 } }",
            """
            enum class E { A, B }
            fun read(): E = E.B
            fun test() { var u = E.A; u = read(); val x = when (u) { E.A -> 1 } }
            """,
            """
            enum class E { A, B }
            fun test() { var v = E.A; v = E.B; val x = when (v) { E.A -> 1 } }
            """,
            """
            enum class E { A, B }
            fun test(c: Boolean) { var w = E.A; if (c) w = E.B; val x = when (w) { E.A -> 1 } }
            """,
        ]
        let packagedSources = sources.enumerated().map { "package value\($0.offset)\n\($0.element)" }
        try withTemporaryFiles(contents: packagedSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            for path in paths {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0004" }.count == 1)
            }
        }
    }

    @Test func testReassignmentAndBranchJoinKeepNarrowing() throws {
        let source = """
        enum class E { A, B }
        fun test(c: Boolean) {
            var v = E.A
            v = E.A
            val a = when (v) { E.A -> 1 }
            var m = E.A
            if (c) { m = E.A } else { m = E.B }
            val b = when (m) { E.A -> 1; E.B -> 2 }
            var x = E.A
            if (c) { x = E.A }
            val d = when (x) { E.A -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testStandaloneAssignmentNarrowsSingletons() throws {
        let source = """
        enum class E { A, B }
        sealed class S { object O1 : S(); object O2 : S() }
        fun read(): E? = E.B
        fun readE(): E = E.B
        fun readS(): S = S.O2
        fun test() {
            val e: E
            e = E.A
            val a = when (e) { E.A -> 1 }
            var n: E? = read()
            n = E.A
            val b = when (n) { E.A -> 1 }
            var z: E? = E.A
            z = null
            val c = when (z) { null -> 1 }
            var s: S = readS()
            s = S.O1
            val d = when (s) { S.O1 -> 1 }
            var v = E.A
            v = readE()
            v = E.B
            val f = when (v) { E.B -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testNullableEqualityNarrowingIsExhaustive() throws {
        let source = """
        enum class E { A, B }
        fun test(e: E?): Int {
            if (e == E.A) return 0
            return when (e) { E.B -> 1; null -> 2 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
