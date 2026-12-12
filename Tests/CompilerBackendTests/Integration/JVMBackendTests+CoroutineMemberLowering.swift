#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test func coroutineMemberBuilderPreservesReceiverAndArgumentOrder() throws {
        let path = "/virtual/CoroutineMemberOrder.kt"
        let source = """
        import kotlin.coroutines.*
        fun receiver(x: Continuation<String>): Continuation<String> = x
        fun argument(): String = "ok"
        fun resultReceiver(x: Result<String>): Result<String> = x
        fun <T> Result<T>.isSuccess(): Boolean = false
        fun shadow(x: Result<String>): Boolean = resultReceiver(x).isSuccess()
        fun intrinsic(x: Result<String>): Boolean = resultReceiver(x).isSuccess
        fun exercise(x: Continuation<String>) {
            receiver(x).resume(argument())
        }
        """
        let options = CompilerOptions(
            moduleName: "CoroutineMemberOrder", inputs: [path],
            outputPath: "/virtual/CoroutineMemberOrder.jar", emit: .jvmJar, target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(
            options: options, inMemorySources: [path: Data(source.utf8)]
        )
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
        let program = try #require(frontend.context.jvmProgram)
        let exercise = try #require(program.functions.first { $0.reference.name == "exercise" })
        let calls = exercise.instructions.compactMap { instruction -> String? in
            switch instruction {
            case let .call(function, _, _): return function.name
            case let .foreignCall(method, _, _, _) where method.owner == "kotlin/coroutines/Continuation":
                return method.name
            default: return nil
            }
        }
        #expect(calls == ["receiver", "argument", "resumeWith"])
        func resultPath(_ name: String) throws -> [String] {
            let function = try #require(program.functions.first { $0.reference.name == name })
            return function.instructions.compactMap { instruction in
                switch instruction {
                case let .call(target, _, _): return target.name
                case .instanceOf(_, "kotlin/Result$Failure", _): return "instanceof Failure"
                default: return nil
                }
            }
        }
        #expect(try resultPath("intrinsic") == ["resultReceiver", "instanceof Failure"])
        #expect(try resultPath("shadow") == ["resultReceiver", "isSuccess"])
    }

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
