#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmContinuationImplCapturesContextAtConstruction() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.coroutines.Continuation;
            import kotlin.coroutines.CoroutineContext;
            import kotlin.coroutines.EmptyCoroutineContext;
            import kotlin.coroutines.jvm.internal.ContinuationImpl;

            public final class Driver {
                private static final class Completion implements Continuation<Object> {
                    int reads;
                    boolean installed;
                    public CoroutineContext getContext() {
                        if (installed) throw new AssertionError("Completion context read after installation");
                        reads++;
                        return EmptyCoroutineContext.INSTANCE;
                    }
                    public void resumeWith(Object result) {}
                }

                private static final class Frame extends ContinuationImpl {
                    Frame(Continuation<Object> completion) { super(completion); }
                    Frame(Continuation<Object> completion, CoroutineContext context) { super(completion, context); }
                    @Override protected Object invokeSuspend(Object result) { return result; }
                }

                public static void main(String[] args) {
                    Completion completion = new Completion();
                    Frame first = new Frame(completion);
                    completion.installed = true;
                    System.out.println(first.getContext() == EmptyCoroutineContext.INSTANCE);
                    System.out.println(first.getContext() == EmptyCoroutineContext.INSTANCE);
                    System.out.println(completion.reads);
                    Frame explicit = new Frame(completion, EmptyCoroutineContext.INSTANCE);
                    System.out.println(explicit.getContext() == EmptyCoroutineContext.INSTANCE);
                    System.out.println(completion.reads);
                }
            }
            """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let official = try m11Runtime()
            let compiled = try jvmTool("javac", ["-cp", official, "Driver.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let expected = try java(["-Xverify:all", "-cp", root.path + ":" + official, "Driver"])
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "Driver"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "true\ntrue\n1\ntrue\n1\n")
            #expect(result.stdout == expected.stdout)
        }
    }

    @Test
    func kotlinSuspendContinuationCapturesContextAtConstruction() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.coroutines.*

            class Completion : Continuation<Any?> {
                var installed = false
                var reads = 0
                override val context: CoroutineContext
                    get() {
                        if (installed) throw AssertionError("context read after install")
                        reads++
                        return EmptyCoroutineContext
                    }
                override fun resumeWith(result: Result<Any?>) {}
            }

            fun main() {
                val block: suspend () -> Int = { 1 }
                val completion = Completion()
                val frame = block.createCoroutine(completion)
                completion.installed = true
                println(frame.context === EmptyCoroutineContext)
                println(frame.context === EmptyCoroutineContext)
                println(completion.reads)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let official = try m11Runtime()
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let expected = try java(["-Xverify:all", "-cp", app.path + ":" + official, "ProbeKt"])
            let result = try java(["-Xverify:all", "-cp", app.path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == expected.stdout)
            #expect(result.stdout.contains("true"))
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func safeContinuationConstructorsAndStateTransitions(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM7Coroutine("""
            import kotlin.coroutines.*
            import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED

            @Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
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

    @Test
    func safeContinuationRequiresVisibilitySuppression() throws {
        try assertJVMDiagnostics(
            """
        import kotlin.coroutines.*

        fun probe(completion: Continuation<Int>) {
            SafeContinuation(completion)
        }
        """,
            expectedDiagnostics: [.error("KSWIFTK-SEMA-0044", containing: "SafeContinuation")],
            mode: .jvmClass
        )
        try assertJVMDiagnostics(
            """
        import kotlin.coroutines.*

        fun probe(completion: Continuation<Int>) {
            @Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
            val safe = SafeContinuation(completion)
            println(safe.getOrThrow())
        }
        """,
            expectedDiagnostics: [.error("KSWIFTK-SEMA-0044", containing: "getOrThrow")],
            mode: .jvmClass
        )
    }
}
#endif
