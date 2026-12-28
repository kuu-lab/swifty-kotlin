#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImplicitNothingReturnTypeTests {
    @Test(arguments: [
        "fun probe(e: Throwable) = throw e",
        "private fun probe(e: Throwable) = throw e",
        "class Owner(val e: Throwable) { fun probe() = throw e }",
        "fun outer(e: Throwable) { fun probe() = throw e }",
        "fun fail(e: Throwable): Nothing = throw e; fun probe(e: Throwable) = fail(e)",
        "fun probe(e: Throwable, flag: Boolean) = if (flag) throw e else throw e",
    ])
    func namedFunctionsRequireExplicitNothingReturnType(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-IMPLICIT-NOTHING-RETURN")], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-IMPLICIT-NOTHING-RETURN").count == 1)
    }
    @Test(arguments: [
        "fun probe(e: Throwable): Nothing = throw e; fun block(e: Throwable) { throw e }; fun nullable() = null; class P(val e: Throwable) { val ordinary get() = 1; val explicit: Nothing get() = throw e }",
        "interface I { fun f(): Int }; class C(val e: Throwable): I { override fun f() = throw e }",
        "fun box(e: Throwable) { val anon = fun() = throw e; val lambda = { throw e }; val local = throw e }",
        "@file:Suppress(\"IMPLICIT_NOTHING_RETURN_TYPE\")\nfun probe(e: Throwable) = throw e",
    ])
    func explicitOverrideAnonymousAndSuppressedReturnsStayValid(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty)
    }
}
/// kotlinc rejects a `return` bound to a function or accessor declared with
/// an `= expression` body **without** an explicit return type
/// (`fun f() = return`), including `return` nested in `if`/`when`/`try`
/// branches — `return` is not an expression, unlike `throw`. With a declared
/// return type the same `return` is legal and merely type-checked. A
/// `return` that crosses an inline-lambda boundary to reach the
/// expression-body function only warns under kotlinc (KTLC-288), so it stays
/// accepted here as well (KUU-2989).
@Suite
struct ReturnInExpressionBodyTests {

    @Test func testReturnInExpressionBodySema() throws {
        let sources: [String] = [
            // 0: bare return as the whole expression body
            """
            package sample0
            fun f() = return

            """,

            // 1: return nested in an `if` branch of the expression body
            """
            package sample1
            fun f(c: Boolean) = if (c) return else 0

            """,

            // 2: return nested in a `try` block of the expression body
            """
            package sample2
            fun f() = try { return } finally {}

            """,

            // 3: a labeled return naming the function itself
            """
            package sample3
            fun f() = return@f

            """,

            // 4: an expression-bodied getter without declared property type
            """
            package sample4
            val g
                get() = return

            """,

            // 5: an expression-bodied local function
            """
            package sample5
            fun outer() {
                fun g() = return
            }

            """,

            // 6: control — an explicit return type makes `return` legal
            """
            package sample6
            fun f(): Unit = return
            fun g(): Int = return 1
            fun h(c: Boolean): Unit = if (c) return else Unit
            fun i(): Unit = try { return } finally {}

            """,

            // 7: control — kotlinc only warns for a non-local return that
            // crosses an inline lambda (KTLC-288), so it stays accepted
            """
            package sample7
            inline fun runInline(block: () -> Unit) { block() }
            fun f() = runInline { return }

            """,

            // 8: control — a lambda-labeled return targets the lambda, not f
            """
            package sample8
            inline fun runInline(block: () -> Unit) { block() }
            fun f() = runInline { return@runInline }

            """,

            // 9: control — an explicit property type leaves the getter legal
            """
            package sample9
            val g: Unit
                get() = return

            """,

            // 10: control — block bodies keep plain and labeled returns legal
            """
            package sample10
            fun f() {
                return@f
            }
            fun g() {
                return
            }

            """,

            // 11: control — a non-local return in a block body stays legal
            """
            package sample11
            inline fun runInline(block: () -> Unit) { block() }
            fun f() {
                runInline { return }
            }

            """,

            // 12: control — a block-bodied member re-derives the flag
            """
            package sample12
            fun f() = object {
                fun m() { return }
            }

            """,

            // 13: control — `throw` is a real expression and stays legal
            """
            package sample13
            fun f(): Nothing = throw Exception("boom")

            """,

            // 14: control — a local function with an explicit return type
            """
            package sample14
            fun outer() {
                fun g(): Unit = return
            }

            """,

            // 15: break was already rejected outside loops (SEMA-0018)
            """
            package sample15
            fun f() = break

            """,

            // 16: continue was already rejected outside loops (SEMA-0019)
            """
            package sample16
            fun f() = continue

            """,
            // 17-18: both bare and valued return constraints keep their mismatch diagnostic.
            """
            package sample17
            fun f(): Int { return }
            """,
            """
            package sample18
            fun f(): Int { return "wrong" }
            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            // 0-5: every `return` prohibited in an expression body without a
            // declared return type is rejected with the dedicated diagnostic.
            for index in 0 ... 5 {
                let diags = diagnosticsForPath(paths[index], in: ctx)
                #expect(
                    diags.contains(where: { $0.code == "KSWIFTK-SEMA-0311" && $0.severity == .error }),
                    "return prohibited in an implicit-typed expression body must be rejected (case \(index)): \(diags.map { "\($0.code): \($0.message)" })"
                )
            }
            // 6-14: declared return types, lambda-labeled/non-local returns,
            // block bodies, nested functions, and `throw` stay legal.
            for index in 6 ... 14 {
                let diags = diagnosticsForPath(paths[index], in: ctx)
                #expect(
                    !diags.contains(where: { $0.severity == .error }),
                    "case \(index) must compile without errors: \(diags.map { "\($0.code): \($0.message)" })"
                )
            }
            for index in 17 ... 18 {
                let diags = diagnosticsForPath(paths[index], in: ctx)
                #expect(diags.contains {
                    $0.code == "KSWIFTK-SEMA-0469" && $0.severity == .error
                        && $0.message.contains("Return type mismatch.")
                })
            }
            // 15-16: break/continue keep their pre-existing loop diagnostics.
            for (index, code) in [(15, "KSWIFTK-SEMA-0018"), (16, "KSWIFTK-SEMA-0019")] {
                let diags = diagnosticsForPath(paths[index], in: ctx)
                #expect(
                    diags.contains(where: { $0.code == code && $0.severity == .error }),
                    "case \(index) must be rejected with \(code): \(diags.map { "\($0.code): \($0.message)" })"
                )
            }
        }
    }
}

@Suite
struct ReturnOutsideFunctionTests {

    @Test func testReturnInTopLevelPropertyInitializerIsRejected() throws {
        let sources = [
            """
            val x = return
            fun main() {}
            """,
            """
            fun f() {
                val x = return
            }
            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0042", atLeast: true)], includeStdlib: false)

        let topLevelDiagnostics = diagnosticsForPath(ctx.inputPath(), in: ctx)
        #expect(
            topLevelDiagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0042" && $0.severity == .error
            },
            "return in a top-level property initializer must be rejected: \(topLevelDiagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
        )

        let localDiagnostics = diagnosticsForPath(ctx.inputPath(1), in: ctx)
        #expect(
            !localDiagnostics.contains(where: { $0.severity == .error }),
            "return in a local property initializer must keep targeting its function: \(localDiagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
        )
    }
}

@Suite
struct LabeledReturnReachabilityTests {

    @Test func testStatementsAfterLocalReturnFromInlineLambdaRemainReachable() throws {
        let source = """
        fun main() {
            run r@{
                println("run")
                return@r
                throw IllegalStateException("unreachable in lambda")
            }
            listOf(1, 2).forEach lit@{ println(it) }
        }
        fun conditional(flag: Boolean) {
            run branch@{ if (flag) return@branch else return@branch }
            println("after conditional")
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0096", atLeast: true)], includeStdlib: true)

        let diagnostics = diagnosticsForPath(ctx.options.inputs[0], in: ctx)
        let unreachableDiagnostics = diagnostics.filter { $0.code == "KSWIFTK-SEMA-0096" }
        #expect(unreachableDiagnostics.count == 1, "Expected only the statement inside the lambda to be unreachable, got: \(diagnostics)")
        let throwOffset = source.components(separatedBy: "throw IllegalStateException")[0].utf8.count
        #expect(unreachableDiagnostics.first?.primaryRange?.start.offset == throwOffset)
    }

    @Test func testStatementsAfterLocalReturnFromNonInlineLambdaRemainReachable() throws {
        let source = """
        fun <T> consume(block: () -> T): T = block()
        fun main() {
            consume local@{ return@local }
            println("after")
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let diagnostics = diagnosticsForPath(ctx.options.inputs[0], in: ctx)
        #expect(!diagnostics.contains { $0.code == "KSWIFTK-SEMA-0096" }, "Got: \(diagnostics)")
    }

    @Test func testNonLocalReturnFromInlineLambdaStillMakesFollowingCodeUnreachable() throws {
        let ctx = try semaContext(from: """
        fun main() {
            run { return }
            println("unreachable")
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0096", atLeast: true)], includeStdlib: true)

        let diagnostics = diagnosticsForPath(ctx.options.inputs[0], in: ctx)
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0096" }, "Got: \(diagnostics)")
    }
}

@Suite
struct DefinitelyNullMemberCallDiagnosticTests {
    @Test(arguments: ["write", "writeX"])
    func reportsUnsafeNullableReceiverForDeclaredMemberAfterNullAssignment(callee: String) throws {
        let ctx = makeContextFromSource("""
        class Buf {
            fun write(c: Long) {}
            fun writeX(c: Long) {}
        }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.\(callee)(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(
            ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0026" },
            "Expected KSWIFTK-SEMA-0026, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
        #expect(
            diagnostic.message == "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver."
        )
        #expect(
            !ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0480" || $0.code == "KSWIFTK-SEMA-0024"
            },
            "Expected the nullable-receiver diagnostic, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test func validNullableExtensionStillResolvesAfterNullAssignment() throws {
        let ctx = try semaContext(from: """
        class Buf {
            fun write(c: Long) {}
        }
        fun Buf?.writeX(c: Long) {}
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.writeX(1L)
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("writeX")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .memberCall(_, callee, _, _, _) = expr, callee == name else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let extensionSymbol = try #require(ctx.symbol("writeX"))
        #expect(binding.chosenCallee == extensionSymbol)
        #expect(binding.parameterMapping == [0: 0])
    }

    @Test func nullableExtensionMissingArgumentKeepsMissingParameterDiagnostic() throws {
        let ctx = makeContextFromSource("""
        class Buf {
            fun write(c: Long) {}
        }
        fun Buf?.writeY(c: Long, d: Long) {}
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.writeY(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(
            ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0480" },
            "Expected KSWIFTK-SEMA-0480, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
        #expect(diagnostic.message == "No value passed for parameter 'd'.")
        #expect(
            !ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
            "Expected the missing-parameter diagnostic to remain, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test func genuineMissingMemberStillReportsUnresolvedMember() throws {
        let ctx = makeContextFromSource("""
        class Buf {
            fun write(c: Long) {}
        }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.missing(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        #expect(
            !ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
            "Expected the lookup diagnostic to remain, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test(arguments: ["write", "writeX"])
    func privateDeclaredMemberStillReportsVisibilityAfterNullAssignment(callee: String) throws {
        let ctx = makeContextFromSource("""
        class Buf {
            private fun write(c: Long) {}
            private fun writeX(c: Long) {}
        }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.\(callee)(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(
            ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0040" },
            "Expected KSWIFTK-SEMA-0040, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
        #expect(diagnostic.message == "Cannot access '\(callee)': it is private.")
        #expect(
            !ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0026"
            },
            "Expected the visibility diagnostic, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }
}

@Suite
struct DefinitelyNonNullIntegerLiteralTests {
    @Test
    func nullableTypeArgumentProvidesByteLiteralContextForDefinitelyNonNullParameter() throws {
        let ctx = try semaContext(from: """
        fun <T : Any?> accept(value: T & Any): T & Any = value
        fun accepted(): Byte = accept<Byte?>(127)
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }

    @Test
    func nullableTypeArgumentDoesNotAllowNullForDefinitelyNonNullParameter() throws {
        _ = try semaContext(
            from: """
            fun <T : Any?> accept(value: T & Any): T & Any = value
            fun rejected(): Byte = accept<Byte?>(null)
            """,
            expecting: [.error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch.")],
            includeStdlib: false
        )
    }
}

@Suite
struct NegatedBooleanContractTests {
    @Test
    func normalAndConditionalReturnsUseTheFalseArgumentBranch() throws {
        let declarations = """
        import kotlin.contracts.*
        @OptIn(ExperimentalContracts::class)
        fun reject(actual: Boolean) {
            contract { returns() implies (!actual) }
            if (actual) throw IllegalArgumentException()
        }
        @OptIn(ExperimentalContracts::class)
        fun rejected(actual: Boolean): Boolean {
            contract { returns(true) implies (!actual) }
            return !actual
        }
        """
        let positive = [
            "reject(x == null); println(x.length)",
            "reject(actual = x == null); println(x.length)",
            "if (rejected(x == null)) println(x.length)",
            "if (!rejected(x == null)) {} else println(x.length)",
        ]
        let negative = [
            "rejected(x == null); println(x.length)",
            "if (!rejected(x == null)) println(x.length)",
            "if (rejected(x == null)) {} else println(x.length)",
        ]
        let sources = (positive + negative).enumerated().map { index, body in
            "package negatedContract\(index)\n" + declarations + "\nfun probe(x: String?) { \(body) }"
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(positive.count) {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "\(path): \(errors)")
            }
            for path in paths.dropFirst(positive.count) {
                assertHasDiagnostic("KSWIFTK-SEMA-0026", in: diagnosticsForPath(path, in: ctx))
            }
        }
    }
}
#endif
