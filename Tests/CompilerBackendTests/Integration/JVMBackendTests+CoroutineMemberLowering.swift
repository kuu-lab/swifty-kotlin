#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func coroutineMemberLoweringPreservesReceiverAndArgumentOrder(mode: EmitMode) throws {
        try withWorkspace { root in
            let expected = "start-receiver\nstart-completion\nbody\nstart-completion\ndone\ncreate-receiver\ncreate-dispatch\ncreate-completion\ncreated\nresume-receiver\nresume-argument\nscoped-body\ncreate-completion\ncreate-dispatch!\ncontext-owner\ncontext:true\nreject-completion\nreject-receiver\nreject-argument\nreject-completion\nreject-argument\nsuccess-receiver\ntrue\nshadow-receiver\nshadow-body\nfalse\nfallback-receiver\nfallback\nfailure-receiver\ntrue\nfailure-receiver-2\nbad\nthrow-receiver\nok\n"
            let result = try compile("""
            import kotlin.coroutines.*

            fun <T> Result<T>.isSuccess(): Boolean {
                println("shadow-body")
                return false
            }

            fun <T> Result<T>.fallbackValue(): String = "fallback"

            fun mark(value: String): String {
                println(value)
                return value
            }

            fun completion(label: String): Continuation<String> {
                println(label)
                return object : Continuation<String> {
                    override val context: CoroutineContext get() = EmptyCoroutineContext
                    override fun resumeWith(result: Result<String>) {
                        val failure = result.exceptionOrNull()
                        println(label)
                        if (failure == null) println(result.getOrThrow()) else println(failure.message)
                    }
                }
            }

            fun operation(label: String): suspend () -> String {
                println(label)
                return {
                    mark("body")
                    "done"
                }
            }

            fun scopedOperation(label: String): suspend String.() -> String {
                println(label)
                return {
                    mark("scoped-body")
                    this + "!"
                }
            }

            fun <T> continuation(label: String, value: Continuation<T>): Continuation<T> {
                println(label)
                return value
            }

            fun unitValue(label: String): Unit {
                println(label)
                return Unit
            }

            fun throwable(label: String): Throwable {
                println(label)
                return IllegalStateException(label)
            }

            fun successful(label: String): Result<String> {
                println(label)
                return Result.success("ok")
            }

            fun failed(label: String): Result<String> {
                println(label)
                return Result.failure<String>(IllegalStateException("bad"))
            }

            fun main() {
                operation("start-receiver").startCoroutine(completion("start-completion"))

                val coroutine = scopedOperation("create-receiver").createCoroutine(
                    mark("create-dispatch"),
                    completion("create-completion")
                )
                println("created")
                continuation("resume-receiver", coroutine).resume(unitValue("resume-argument"))

                println("context:" + (completion("context-owner").context === EmptyCoroutineContext))

                val rejecting = completion("reject-completion")
                continuation("reject-receiver", rejecting).resumeWithException(throwable("reject-argument"))

                println(successful("success-receiver").isSuccess)
                println(successful("shadow-receiver").isSuccess())
                println(successful("fallback-receiver").fallbackValue())
                println(failed("failure-receiver").isFailure)
                println(failed("failure-receiver-2").exceptionOrNull()?.message)
                println(successful("throw-receiver").getOrThrow())
            }
            """, root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            // The reference JAR also provides the official coroutine runtime. The
            // generated classes come first so its duplicate HelloKt cannot mask them.
            _ = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            let reference = root.appendingPathComponent("reference.jar").path
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let generated = try java(["-cp", artifact + ":" + reference, "HelloKt"])
            #expect(generated.stdout == expected, "generated stdout:\n\(generated.stdout)\nstderr:\n\(generated.stderr)")
            let referenceRun = try java(["-jar", reference])
            #expect(referenceRun.stdout == expected, "reference stdout:\n\(referenceRun.stdout)\nstderr:\n\(referenceRun.stderr)")
        }
    }
}
#endif
