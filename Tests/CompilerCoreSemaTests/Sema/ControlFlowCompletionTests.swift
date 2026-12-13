@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Sema-surface tests for `while(true)` / `do while(true)` infinite loops.
///
/// KSP-CAP-004: constant-true loops with no `break` targeting the loop are
/// typed as `Nothing`, so functions that return inside the loop (or that have
/// a `Nothing` return type) pass type checking.
@Suite
struct InfiniteLoopTypeCheckingTests {

    @Test func testInfiniteLoopTypeCheckingSema() throws {
        let sources: [String] = [
            // testWhileTrueReturnLoopSatisfiesReturnType
            """
            package sample0
                    fun f(cond: Boolean): Int {
                        while (true) {
                            if (cond) return 1
                        }
                    }

            """,

            // testWhileTrueBreakLoopIsUnit
            """
            package sample1
                    fun f(cond: Boolean) {
                        while (true) {
                            if (cond) break
                        }
                    }

            """,

            // testNothingReturnInfiniteLoop
            """
            package sample2
                    fun never(): Nothing {
                        while (true) {}
                    }

            """,

            // testDoWhileTrueReturnLoopSatisfiesReturnType
            """
            package sample3
                    fun f(cond: Boolean): Int {
                        do {
                            if (cond) return 1
                        } while (true)
                    }

            """,

            // testLabeledWhileTrueBreakIsUnit
            """
            package sample4
                    fun f(cond: Boolean) {
                        loop@ while (true) {
                            if (cond) break@loop
                        }
                    }

            """,

            // testNestedInnerBreakDoesNotReleaseOuterLoop
            """
            package sample5
                    fun f(cond: Boolean): Int {
                        outer@ while (true) {
                            while (true) {
                                if (cond) break
                            }
                        }
                    }

            """,

            // testLocalClassInsideWhileTrueDoesNotCrashBreakScan
            """
            package sample6
                    fun f(cond: Boolean) {
                        while (true) {
                            class Local { fun g() = 1 }
                            if (cond) break
                        }
                    }

            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            // testWhileTrueReturnLoopSatisfiesReturnType
            do {
                let samplePath = paths[0]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                #expect(
                    !sampleDiags.contains(where: { $0.severity == .error }),
                    "while(true) with a return inside should satisfy an Int return type: \(sampleDiags.map { $0.message })"
                )
            }
            // testWhileTrueBreakLoopIsUnit
            do {
                let samplePath = paths[1]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                #expect(
                    !sampleDiags.contains(where: { $0.severity == .error }),
                    "while(true) with a break inside should type as Unit: \(sampleDiags.map { $0.message })"
                )
            }
            // testNothingReturnInfiniteLoop
            do {
                let samplePath = paths[2]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                #expect(
                    !sampleDiags.contains(where: { $0.severity == .error }),
                    "while(true) {} should satisfy a Nothing return type: \(sampleDiags.map { $0.message })"
                )
            }
            // testDoWhileTrueReturnLoopSatisfiesReturnType
            do {
                let samplePath = paths[3]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                #expect(
                    !sampleDiags.contains(where: { $0.severity == .error }),
                    "do { ... } while(true) with a return inside should satisfy an Int return type: \(sampleDiags.map { $0.message })"
                )
            }
            // testLabeledWhileTrueBreakIsUnit
            do {
                let samplePath = paths[4]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                #expect(
                    !sampleDiags.contains(where: { $0.severity == .error }),
                    "labeled while(true) with a matching break should type as Unit: \(sampleDiags.map { $0.message })"
                )
            }
            // testNestedInnerBreakDoesNotReleaseOuterLoop
            do {
                let samplePath = paths[5]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                #expect(
                    !sampleDiags.contains(where: { $0.severity == .error }),
                    "inner while(true) break should not make the outer infinite loop Unit-typed: \(sampleDiags.map { $0.message })"
                )
            }
            // testLocalClassInsideWhileTrueDoesNotCrashBreakScan
            do {
                let samplePath = paths[6]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                #expect(
                    !sampleDiags.contains(where: { $0.severity == .error }),
                    "while(true) containing a local class must not crash the break-target scan: \(sampleDiags.map { $0.message })"
                )
            }

        }
    }



    @Test func testDoWhileTerminatingBodySatisfiesReturnType() throws {
        let ctx = try semaContext(
            from: """
        fun fromBody(): String { do { return "body" } while (false) }
        fun nested(): String { do { while (true) { return "nested" } } while (false) }
        """,
            moduleName: "DoWhileTerminatingBody",
            emit: .kirDump,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
    }

    @Test(arguments: [
        "fun fromBreak(): String { do { break } while (false) }",
        "fun fromBreak(): String { do { run { break } } while (false) }",
        "fun fromContinue(): String { do { run { continue } } while (false) }",
    ])
    func testDoWhileBreakDoesNotSatisfyReturnType(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], moduleName: "DoWhileBreak", emit: .kirDump, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(!errors.isEmpty)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0469" }, "\(errors.map(\.message))")
    }

}

@Suite
struct DoWhileNewlineInForTests {
    @Test
    func doWhileConditionReadsAssignmentInsideForBody() throws {
        let source = """
        class Cursor {
            operator fun hasNext(): Boolean = false
            operator fun next(): Int = 0
        }
        class Values { operator fun iterator(): Cursor = Cursor() }

        fun main() {
            for (c in Values()) {
                var input: Int
                do {
                    input = 1
                }
                while (input != 2)
                input
            }
        }
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }
}

@Suite
struct LineSeparatedLoopLabelBindingTests {
    @Test
    func lineSeparatedLabelsResolveForBreakAndContinue() throws {
        let context = try semaContext(from: """
        fun test() {
            var n = 0
            outer@
            for (i in 0 until 3) {
                for (j in 0 until 3) {
                    if (i + j > 1) break@outer
                    n++
                }
            }

            whileLoop@
            while (n < 2) {
                n++
                continue@whileLoop
            }

            doLoop@
            do {
                n++
                break@doLoop
            } while (n < 10)
        }
        """, includeStdlib: true)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")
    }
}

@Suite
struct FinallyCompletionTests {
    @Test func testTerminatingFinallyCompletesBlockBodiesWithoutTrailingReturn() throws {
        let ctx = try semaContext(from: [
            """
            fun escape(): Int {
                try { println("try") } finally { return 36 }
            }
            fun caught(): Int {
                try { println("try") }
                catch (e: Exception) { println("catch") }
                finally { return 37 }
            }
            fun nested(): Int {
                try { println("outer") }
                finally { try { println("inner") } finally { return 38 } }
            }
            fun branches(flag: Boolean): Int {
                if (flag) {
                    try { println("left") } finally { return 39 }
                } else {
                    try { println("right") } finally { return 40 }
                }
            }
            fun exhaustive(flag: Boolean): Int {
                when (flag) {
                    true -> try { println("true") } finally { return 41 }
                    false -> try { println("false") } finally { return 42 }
                }
            }
            fun subjectless(flag: Boolean): Int {
                when {
                    flag -> try { println("yes") } finally { return 43 }
                    else -> try { println("no") } finally { return 44 }
                }
            }
            fun conditional(flag: Boolean): Int {
                try { println("try") }
                finally { if (flag) return 45 else return 46 }
            }
            fun throwing(): Int {
                try { println("try") } finally { throw IllegalStateException("cleanup") }
            }
            fun fail(): Nothing = throw IllegalStateException("cleanup")
            fun nothingCall(): Int {
                try { println("try") } finally { fail() }
            }
            fun initializer(): Int {
                val ignored = try { 1 } finally { return 47 }
            }
            fun argument(): Int {
                println(try { 1 } finally { return 48 })
            }
            fun nestedCatch(): Int {
                try {
                    try { println("inner") } finally { return 49 }
                } catch (e: Exception) { return 50 }
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testFinallyDoesNotChangeTryExpressionStaticTypes() throws {
        let ctx = try semaContext(from: [
            """
            fun escape(): Int {
                try { println("try") } finally { return 36 }
            }
            fun value(): String {
                val ignored: Int = try { 1 } catch (e: Exception) { 2 } finally { return "escape" }
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let tryIDs = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { _, expr in
            if case .tryExpr = expr { return true }
            return false
        }
        let tryTypes = try tryIDs.map { try #require(sema.bindings.exprType(for: $0)) }
        #expect(tryTypes == [sema.types.unitType, sema.types.intType])
    }

    @Test func testFallthroughAndInvalidReturnRemainRejected() throws {
        let sources = [
            "fun f(flag: Boolean): Int { try { println(1) } finally { if (flag) return 36 } }",
            "fun f(): Int { try { println(1) } finally { 36 } }",
            "fun f(): Int { try { println(1) } finally { return \"wrong\" } }",
            "fun f(flag: Boolean): Int { if (flag) try { println(1) } finally { return 36 } }",
            "fun f(flag: Boolean): Int { when { flag -> try { println(1) } finally { return 36 } } }",
            "fun f(): Int { try { println(1) } finally { val deferred = label@ { return@label 36 } } }",
            "fun f(): Int { try { try { println(1) } finally { throw IllegalStateException(\"caught\") } } catch (e: Exception) { println(2) } }",
            "fun f(flag: Boolean): Int { flag && (try { true } finally { return 36 }) }",
            "fun f(value: Int?): Int { value ?: (try { 1 } finally { return 36 }) }",
            "fun f(value: String?): Int { value?.contains(try { \"x\" } finally { return 36 }) }",
            "fun f(): String { val x: String = try { 1 } finally { return \"escape\" } }",
        ]
        let ctx = makeContextFromSources(sources.enumerated().map { index, source in
            "package sample\(index)\n\(source)"
        }, includeStdlib: true)
        try runSema(ctx)
        for index in sources.indices {
            let diagnostics = diagnosticsForPath(ctx.options.inputs[index], in: ctx)
            // The `try/finally` result or the non-local return mismatches the
            // enclosing expected type — both surface as position-specific
            // diagnostics (initializer 0458 or return 0459).
            #expect(diagnostics.contains {
                $0.severity == .error && ($0.code == "KSWIFTK-SEMA-0468" || $0.code == "KSWIFTK-SEMA-0469")
            }, "\(diagnostics)")
        }
    }

    @Test func testStatementsAfterTerminatingFinallyAreUnreachableButChecked() throws {
        let ctx = makeContextFromSources([
            """
            fun escape(): Int {
                try { println("try") } finally { return 36 }
                return "wrong"
            }
            """
        ], includeStdlib: true)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0096", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0469", in: ctx)
    }
}

@Suite
struct TryPostfixIncrementTypingTests {
    @Test func testTryBranchKeepsScalarPostfixIncrementOldValueType() throws {
        let ctx = try semaContext(from: [
            """
            var counter = 0

            fun postfixWithFinally(): Int {
                counter = 1
                return try { counter++ } finally { counter++ }
            }

            fun postfixWithCatchAndFinally(): Int {
                counter = 1
                return try { counter++ }
                catch (e: Throwable) { 42 }
                finally { counter++ }
            }

            fun prefixWithFinally(): Int {
                counter = 1
                return try { ++counter } finally { counter++ }
            }

            fun postfixWithTrailingValue(): Int {
                return try { counter++; counter } finally { counter++ }
            }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let tryExprIDs = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { _, expr in
            if case .tryExpr = expr { return true }
            return false
        }
        let tryTypes = try tryExprIDs.map { try #require(sema.bindings.exprType(for: $0)) }
        #expect(tryTypes.count == 4)
        #expect(tryTypes.allSatisfy { $0 == sema.types.intType })
    }

    @Test func testDiscardedTryPostfixIncrementRemainsAStatement() throws {
        let ctx = try semaContext(from: [
            """
            var counter = 0

            fun discardTryResult() {
                try { counter++ } finally { counter++ }
                counter++
            }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct TryStatementExpectedTypeInferenceTests {
    @Test
    func discardedTryResultDoesNotConstrainGenericCallsToUnit() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val empty = emptyArray<Int>()
            try { empty.reduceRight { x, y -> x + y } }
            catch (e: UnsupportedOperationException) { println(e.message) }
        }
        fun value(empty: Array<Int>): Int =
            try { empty.reduceRight { x, y -> x + y } }
            catch (e: UnsupportedOperationException) { 0 }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
