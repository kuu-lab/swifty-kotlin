@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct KUU2924CallerContinuationTests {
    @Test
    func dynamicUninterceptedStartResumesThroughCallerContinuation() throws {
        try compileAndRunKotlin(
            """
            import kotlin.coroutines.Continuation
            import kotlin.coroutines.CoroutineContext
            import kotlin.coroutines.EmptyCoroutineContext
            import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
            import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn
            import kotlin.coroutines.intrinsics.startCoroutineUninterceptedOrReturn
            import kotlin.coroutines.startCoroutine

            private class CallerContinuation : Continuation<String> {
                var result: String? = null
                override val context: CoroutineContext = EmptyCoroutineContext
                override fun resumeWith(result: Result<String>) {
                    this.result = result.getOrThrow()
                }
            }

            private var parked: Continuation<String>? = null

            private suspend fun park(): String = suspendCoroutineUninterceptedOrReturn { continuation ->
                parked = continuation
                COROUTINE_SUSPENDED
            }

            private suspend fun startInner(inner: suspend () -> String): String =
                suspendCoroutineUninterceptedOrReturn { completion ->
                    inner.startCoroutineUninterceptedOrReturn(completion)
                }

            fun main() {
                val caller = CallerContinuation()
                val operation: suspend () -> String = { startInner { park() + "!" } }
                operation.startCoroutine(caller)

                val continuation = parked
                if (continuation == null) {
                    println("not parked")
                    return
                }
                continuation.resumeWith(Result.success("OK"))
                println(caller.result ?: "incomplete")
            }
            """,
            expectedOutput: "OK!\n",
            moduleName: "KUU2924CallerContinuation",
            allowDefaultStdlibLibrary: false
        )
    }
}

@Suite(.serialized)
struct KUU3179NestedInitLambdaCaptureTests {
    @Test
    func nestedObjectInitBlockForwardsEnclosingCaptures() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            diffCaseSource("kuu_3179_nested_init_run_object_init_lambda_capture.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU3179NestedInitLambdaCapture",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}

@Suite(.serialized)
struct KUU3286SuspendExtensionMultipleContextTests {
    @Test
    func secondContextArgumentSurvivesSuspendExtensionCall() throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.ExperimentalContextParameters::class)
            import kotlin.coroutines.*

            context(u: Unit, s: String)
            suspend fun Int.foo(): String = "${this},${u},${s}"

            fun builder(c: suspend () -> Unit) {
                c.startCoroutine(object : Continuation<Unit> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<Unit>) {
                        result.getOrThrow()
                    }
                })
            }

            fun main() {
                var result = "fail"
                builder { with(Unit) { with("foo") { result = 42.foo() } } }
                println(result)
            }
            """,
            expectedOutput: "42,kotlin.Unit,foo\n",
            moduleName: "KUU3286SuspendExtensionMultipleContext"
        )
    }
}
