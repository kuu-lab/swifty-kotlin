@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// kotlinc `USAGE_IS_NOT_INLINEABLE` / `NON_LOCAL_RETURN_NOT_ALLOWED` parity:
/// an `inline` function's functional parameter that is not `noinline` may
/// only be invoked or forwarded to another `inline` callee's inlinable
/// parameter (KUU-3765).
@Suite
struct InlineParameterUsageValidationTests {
    @Test
    func inlineParameterForwardedToNonInlineCalleeIsRejected() throws {
        let ctx = try semaContext(from: """
        fun launchIt(block: () -> Unit) { block() }
        inline fun use(block: () -> Unit) {
            launchIt(block)
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    @Test
    func inlineParameterForwardedToNonInlineMemberCalleeIsRejected() throws {
        let ctx = try semaContext(from: """
        class Runner {
            fun launchIt(block: () -> Unit) { block() }
        }
        inline fun use(block: () -> Unit) {
            Runner().launchIt(block)
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    @Test
    func inlineParameterInValuePositionIsRejected() throws {
        let ctx = try semaContext(from: """
        inline fun use(block: () -> Unit) {
            val f = block
            f()
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    @Test
    func inlineParameterNonInvokeMemberCallIsRejected() throws {
        let ctx = try semaContext(from: """
        inline fun use(block: () -> Unit) {
            block.hashCode()
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    @Test
    func inlineParameterForwardedToNoinlineParameterIsRejected() throws {
        let ctx = try semaContext(from: """
        inline fun inner(noinline b: () -> Unit) { b() }
        inline fun use(block: () -> Unit) {
            inner(block)
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    @Test
    func crossinlineParameterForwardedToNonInlineCalleeIsRejected() throws {
        let ctx = try semaContext(from: """
        fun launchIt(block: () -> Unit) { block() }
        inline fun use(crossinline block: () -> Unit) {
            launchIt(block)
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    @Test
    func inlineParameterForwardedToCrossinlineParameterIsRejected() throws {
        let ctx = try semaContext(from: """
        inline fun inner(crossinline b: () -> Unit) { b() }
        inline fun use(block: () -> Unit) {
            inner(block)
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0450", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0450", in: ctx)
    }

    @Test
    func inlineParameterInvokedInsideMaterializedLambdaIsRejected() throws {
        let ctx = try semaContext(from: """
        fun launchIt(block: () -> Unit) { block() }
        inline fun use(block: () -> Unit) {
            launchIt { block() }
        }
        fun main() { use { } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0450", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0450", in: ctx)
    }

    /// KUU-4111: bundled stdlib `map` overloads on ranges, collection indices
    /// and primitive arrays are `inline` like upstream Kotlin, so invoking an
    /// `inline` parameter inside their lambda argument stays in the caller's
    /// inlinable context and must not require `crossinline`.
    @Test
    func inlineParameterInvokedInsideInlinedStdlibMapLambdaIsAccepted() throws {
        let ctx = try semaContext(from: """
        inline fun <T, R> List<T>.zipWithNextCircular(transform: (a: T, b: T) -> R): List<R> =
            indices.map { i -> transform(get(i), get((i + 1) % size)) }
        fun main() { listOf(1, 2, 3).zipWithNextCircular { a, b -> a + b } }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func inlineParameterInvokedInsideInlinedRangeAndPrimitiveArrayMapLambdaIsAccepted() throws {
        let ctx = try semaContext(from: """
        inline fun <R> onRange(transform: (Int) -> R): List<R> =
            (0..2).map { transform(it) }
        inline fun <R> onProgression(transform: (Int) -> R): List<R> =
            (0..4 step 2).map { transform(it) }
        inline fun <R> onIntArray(transform: (Int) -> R, a: IntArray): List<R> =
            a.map { transform(it) }
        fun main() {
            onRange { it }
            onProgression { it }
            onIntArray({ it }, intArrayOf(1))
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func directInvocationIsAccepted() throws {
        let ctx = try semaContext(from: """
        inline fun use(block: () -> Unit) {
            block()
            block.invoke()
        }
        fun main() { use { } }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func extensionReceiverParameterInvocationIsAccepted() throws {
        let ctx = try semaContext(from: """
        class Builder {
            fun run() {}
        }
        inline fun use(builder: Builder, block: Builder.() -> Unit) {
            builder.block()
        }
        fun main() { use(Builder()) { run() } }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func forwardToInlinableParameterIsAccepted() throws {
        let ctx = try semaContext(from: """
        inline fun inner(b: () -> Unit) { b() }
        inline fun use(block: () -> Unit) {
            inner(block)
            inner { block() }
        }
        fun main() { use { } }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func noinlineParameterUsageIsAccepted() throws {
        let ctx = try semaContext(from: """
        fun launchIt(block: () -> Unit) { block() }
        inline fun use(noinline block: () -> Unit) {
            launchIt(block)
            val f = block
            f()
        }
        fun main() { use { } }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func crossinlineParameterInsideMaterializedLambdaIsAccepted() throws {
        let ctx = try semaContext(from: """
        fun launchIt(block: () -> Unit) { block() }
        inline fun use(crossinline block: () -> Unit) {
            launchIt { block() }
        }
        fun main() { use { } }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func crossinlineParameterForwardedToCrossinlineParameterIsAccepted() throws {
        let ctx = try semaContext(from: """
        inline fun inner(crossinline b: () -> Unit) { b() }
        inline fun use(crossinline block: () -> Unit) {
            inner(block)
        }
        fun main() { use { } }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func suspendInlineParameterForwardedToNonInlineCalleeIsRejected() throws {
        let ctx = try semaContext(from: """
        suspend fun launchIt(block: suspend () -> Unit) { block() }
        inline suspend fun use(block: suspend () -> Unit) {
            launchIt(block)
        }
        fun main() { }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    // KUU-4098: a `context(C) (P...) -> R` parameter forwards to an `inline`
    // callee however the target spells the same input list — `C.(P...) -> R`,
    // `(C, P...) -> R`, and `context(C) (P...) -> R` share one effective
    // function shape (arrow-core's Raise DSL relies on this).

    @Test
    func contextReceiverParameterForwardedToExtensionFunctionParameterIsAccepted() throws {
        let ctx = try semaContext(from: """
        interface Raise<in E>
        inline fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: Raise<OtherError>.() -> Unit
        ) {
        }
        inline fun <Error, OtherError> Raise<Error>.useCtx(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
            this.withError(transform, block)
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contextReceiverParameterForwardedToPlainFunctionParameterIsAccepted() throws {
        let ctx = try semaContext(from: """
        interface Raise<in E>
        inline fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: (Raise<OtherError>) -> Unit
        ) {
        }
        inline fun <Error, OtherError> Raise<Error>.useCtx(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
            this.withError(transform, block)
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func extensionFunctionParameterForwardedToContextReceiverParameterIsAccepted() throws {
        let ctx = try semaContext(from: """
        interface Raise<in E>
        inline fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
        }
        inline fun <Error, OtherError> Raise<Error>.useExt(
            transform: (OtherError) -> Error,
            block: Raise<OtherError>.() -> Unit
        ) {
            this.withError(transform, block)
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contextReceiverAndValueParametersForwardedToExtensionFunctionParameterIsAccepted() throws {
        // `context(C) (A) -> R` folds to `C.(A) -> R` / `(C, A) -> R`:
        // the context receiver leads, the value parameter follows.
        let ctx = try semaContext(from: """
        interface Raise<in E>
        inline fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: Raise<OtherError>.(Int) -> Unit
        ) {
        }
        inline fun <Error, OtherError> Raise<Error>.useCtx(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) (Int) -> Unit
        ) {
            this.withError(transform, block)
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contextReceiverParameterForwardedThroughImportAliasIsAccepted() throws {
        let ctx = try semaContext(from: [
            """
            package arrow.core.raise
            interface Raise<in E>
            inline fun <Error, OtherError> Raise<Error>.withError(
                transform: (OtherError) -> Error,
                block: Raise<OtherError>.() -> Unit
            ) {
            }
            """,
            """
            package arrow.core.raise.context
            import arrow.core.raise.Raise
            import arrow.core.raise.withError as withErrorExt
            context(raise: Raise<Error>)
            inline fun <Error, OtherError> withError(
                transform: (OtherError) -> Error,
                block: context(Raise<OtherError>) () -> Unit
            ) {
                raise.withErrorExt(transform, block)
            }
            """,
        ], includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contextReceiverParameterForwardedToNonInlineCalleeIsRejected() throws {
        let ctx = try semaContext(from: """
        interface Raise<in E>
        fun <Error, OtherError> Raise<Error>.withError(
            transform: (OtherError) -> Error,
            block: Raise<OtherError>.() -> Unit
        ) {
        }
        inline fun <Error, OtherError> Raise<Error>.useCtx(
            transform: (OtherError) -> Error,
            block: context(Raise<OtherError>) () -> Unit
        ) {
            this.withError(transform, block)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0449", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0449", in: ctx)
    }

    private func assertHasDiagnostic(_ code: String, in ctx: CompilationContext) {
        let found = ctx.diagnostics.diagnostics.contains { $0.code == code }
        let descriptions = ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }
        #expect(found, "Expected diagnostic \(code), got: \(descriptions)")
    }
}

@Suite
struct InlineLambdaDefiniteAssignmentTests {
    @Test
    func testParameterizedInlineContractInitializesCapturedVariable() throws {
        let kinds = ["EXACTLY_ONCE", "AT_LEAST_ONCE", "AT_MOST_ONCE", "UNKNOWN", ""]
        let sources = kinds.enumerated().map { index, kind in
            """
            package parameterizedContract\(index)
            import kotlin.contracts.*
            @OptIn(ExperimentalContracts::class)
            inline fun readFromHead(head: Int, block: (Int) -> Int): Int {
                contract { callsInPlace(block\(kind.isEmpty ? "" : ", InvocationKind.\(kind)")) }
                return block(head)
            }
            fun read(block: (Int) -> Int): Int {
                var result: Int
                readFromHead(block = { array ->
                    result = block(array)
                    result
                }, head = 0)
                return result
            }
            """
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(2) {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "\(path): \(errors)")
            }
            for path in paths.dropFirst(2) {
                assertHasDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
        }
    }

    @Test
    func testParameterizedInlineCallRequiresGuaranteedAssignment() throws {
        let sources = [
            """
            package parameterizedNoContract
            inline fun readFromHead(block: (Int) -> Int): Int = block(0)
            fun read(block: (Int) -> Int): Int {
                var result: Int
                readFromHead { array -> result = block(array); result }
                return result
            }
            """,
            """
            package parameterizedConditionalAssignment
            import kotlin.contracts.*
            @OptIn(ExperimentalContracts::class)
            inline fun readFromHead(block: (Int) -> Int): Int {
                contract { callsInPlace(block, InvocationKind.EXACTLY_ONCE) }
                return block(0)
            }
            fun read(flag: Boolean): Int {
                var result: Int
                readFromHead { array ->
                    if (flag) result = array
                    array
                }
                return result
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths {
                assertHasDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
        }
    }

    @Test
    func testOnlyUnconditionalSingleInvocationInitializesCapturedVariable() throws {
        let sources = [
            """
            package inlineOnceExpression
            inline fun runIt(block: () -> Int): Int = block()
            fun g(block: () -> Int): Int {
                var result: Int
                runIt { result = block(); result }
                return result
            }
            """,
            """
            package inlineOnceBlock
            inline fun runIt(block: () -> Unit) { block() }
            fun g(): Int {
                var result: Int
                runIt { result = 42 }
                return result
            }
            """,
            """
            package inlineNever
            inline fun skip(block: () -> Unit) {}
            fun g(): Int {
                var result: Int
                skip { result = 42 }
                return result
            }
            """,
            """
            package inlineMaybe
            inline fun sometimes(flag: Boolean, block: () -> Unit) {
                if (flag) block()
            }
            fun g(): Int {
                var result: Int
                sometimes(false) { result = 42 }
                return result
            }
            """,
            """
            package ordinaryOnce
            fun runIt(block: () -> Unit) { block() }
            fun g(): Int {
                var result: Int
                runIt { result = 42 }
                return result
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(2) {
                assertNoDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
            for path in paths.dropFirst(2) {
                assertHasDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
        }
    }
}
