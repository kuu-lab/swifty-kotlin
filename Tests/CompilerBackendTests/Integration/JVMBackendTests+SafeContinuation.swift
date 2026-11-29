#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func safeContinuationConstructorsAndStateTransitions(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM7Coroutine("""
            @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
            import kotlin.coroutines.*
            import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED

            fun main() {
                val completion = object : Continuation<Int> {
                    override val context: CoroutineContext get() = EmptyCoroutineContext
                    override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
                }
                println(SafeContinuation(completion, 42).getOrThrow())
                println(SafeContinuation(completion, null).getOrThrow())
                val immediate = SafeContinuation(completion)
                println(immediate.context === EmptyCoroutineContext)
                immediate.resumeWith(Result.success(42))
                println(immediate.getOrThrow())
                try { immediate.resumeWith(Result.success(43)) } catch (e: IllegalStateException) { println(e.message) }

                val suspended = SafeContinuation(completion)
                println(suspended.getOrThrow() === COROUTINE_SUSPENDED)
                suspended.resumeWith(Result.success(9))
                println(suspended.getOrThrow() === COROUTINE_SUSPENDED)
                try { suspended.resumeWith(Result.success(10)) } catch (e: IllegalStateException) { println(e.message) }

                val failed = SafeContinuation(completion)
                failed.resumeWith(Result.failure<Int>(IllegalStateException("failed-before-suspension")))
                try { println(failed.getOrThrow()) } catch (e: IllegalStateException) { println(e.message) }

                val nullable = SafeContinuation(object : Continuation<String?> {
                    override val context: CoroutineContext get() = EmptyCoroutineContext
                    override fun resumeWith(result: Result<String?>) { println("unexpected") }
                })
                nullable.resumeWith(Result.success(null))
                println(nullable.getOrThrow())
            }
            """, expected: "42\nnull\ntrue\n42\nAlready resumed\ntrue\n9\ntrue\nAlready resumed\nfailed-before-suspension\nnull\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func safeContinuationRequiresVisibilitySuppression(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            import kotlin.coroutines.Continuation
            import kotlin.coroutines.SafeContinuation

            fun probe(completion: Continuation<Int>) {
                SafeContinuation(completion).getOrThrow()
            }
            """, root: root, mode: mode)
            #expect(result.0 != 0)
            #expect(result.1.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044" })
        }
    }
}
#endif
