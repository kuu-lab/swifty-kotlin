#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {

    @Test
    func foreignGenericSuspendOverridesEmitErasedBridges() throws {
        try withWorkspace { root in
            try """
            package fixture
            import kotlin.coroutines.resume
            import kotlin.coroutines.suspendCoroutine

            fun interface Sink<in T> {
                suspend fun emit(value: T)
            }
            interface Transform<in T, out R> {
                suspend fun convert(value: T): R
            }

            class Gate {
                private var finish: (() -> Unit)? = null
                suspend fun await(value: Int): Int = suspendCoroutine { continuation ->
                    finish = { continuation.resume(value) }
                }
                fun resume() {
                    val pending = finish ?: error("not suspended")
                    finish = null
                    pending()
                }
            }

            open class InheritedSuspend {
                open suspend fun emit(value: Int) { println("inherited:" + value) }
            }
            fun interface Mapper<in T> { fun apply(value: T): Int }
            fun useMapper(mapper: Mapper<Int>): Int = mapper.apply(4)

            suspend fun use(sink: Sink<Int>, transform: Transform<Number, String>) {
                sink.emit(8)
                println(transform.convert(7))
            }
            """.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
            let provider = root.appendingPathComponent("provider.jar").path
            let produced = try compile("""
            package generated
            import fixture.Sink
            import fixture.Transform
            import fixture.Gate
            import fixture.InheritedSuspend
            import fixture.Mapper

            class Inherited : InheritedSuspend(), Sink<Int>
            class Doubler : Mapper<Int> {
                override fun apply(value: Int): Int = value * 2
            }
            class NumberSink(private val gate: Gate) : Sink<Int> {
                override suspend fun emit(value: Int) { println("value:" + gate.await(value)) }
            }
            class Formatter : Transform<Number, String> {
                override suspend fun convert(value: Number): String = "text:" + value.toInt()
            }
            """, root: root, mode: .jvmJar, classpath: [provider])
            try #require(produced.0 == 0, "\(produced.1.map(\.message))")
            let producer = root.appendingPathComponent("hello.jar").path
            for (type, member) in [("NumberSink", "emit"), ("Formatter", "convert")] {
                let info = try jvmTool("javap", ["-p", "-s", "-v", "-classpath", producer, "generated." + type], root: root)
                #expect(info.stdout.contains(member + "(java.lang.Object, kotlin.coroutines.Continuation)"))
                #expect(info.stdout.contains("ACC_PUBLIC, ACC_BRIDGE, ACC_SYNTHETIC"))
            }
            try """
            import fixture.Gate
            import fixture.use
            import fixture.useMapper
            import fixture.Sink
            import generated.Inherited
            import generated.Doubler
            import generated.Formatter
            import generated.NumberSink
            import kotlin.coroutines.Continuation
            import kotlin.coroutines.CoroutineContext
            import kotlin.coroutines.EmptyCoroutineContext
            import kotlin.coroutines.startCoroutine

            fun main() {
                val gate = Gate()
                val work: suspend () -> Unit = {
                    use(NumberSink(gate), Formatter())
                    val inherited: Sink<Int> = Inherited()
                    inherited.emit(9)
                    println(useMapper(Doubler()))
                }
                work.startCoroutine(object : Continuation<Unit> {
                    override val context: CoroutineContext get() = EmptyCoroutineContext
                    override fun resumeWith(result: Result<Unit>) {
                        result.getOrThrow()
                        println("done")
                    }
                })
                println("paused")
                gate.resume()
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compilerClasspath = provider + ":" + producer
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-cp", compilerClasspath, "-d", "consumer.jar"], root: root)
            let classpath = root.appendingPathComponent("consumer.jar").path + ":" + compilerClasspath + ":" + (try m11Runtime())
            let result = try java(["-Xverify:all", "-cp", classpath, "ConsumerKt"])
            #expect(result.exitCode == 0)
            #expect(result.stdout == "paused\nvalue:8\ntext:7\ninherited:9\n8\ndone\n")
            #expect(result.stderr.isEmpty)
        }
    }
    private func externalSuspendProvider(_ root: URL) throws -> URL {
        try """
        @file:JvmName("SuspendApi")
        package fixture

        import kotlin.coroutines.Continuation
        import kotlin.coroutines.resume
        import kotlin.coroutines.suspendCoroutine

        suspend fun fast(n: Int): Int = n + 1

        @JvmName("fastText")
        suspend fun fast(n: String): String = n + "!"

        suspend fun nullable(n: Int?): Int? = n
        suspend fun pause(gate: Gate): Int = gate.await()

        fun explicit(n: Int, continuation: Continuation<Int>): Any? = n + 3

        class Gate {
            private var pending: Continuation<Int>? = null

            suspend fun getLabel(): String = "ready"
            suspend fun await(): Int = suspendCoroutine { pending = it }

            fun release(value: Int) {
                val continuation = pending!!
                pending = null
                continuation.resume(value)
            }
        }
        """.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
        _ = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
        return root.appendingPathComponent("provider.jar")
    }

    @Test
    func externalKotlinSuspendCallsMatchKotlinc() throws {
        try withWorkspace { root in
            let provider = try externalSuspendProvider(root)
            let runtime = try m11Runtime()
            try """
            package fixture;
            import kotlin.coroutines.Continuation;

            public final class JavaPeer {
                public static int twice(int n) { return n * 2; }
                public static Object explicit(int n, Continuation<? super Integer> continuation) { return n + 4; }
            }
            """.write(to: root.appendingPathComponent("JavaPeer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", runtime, "-d", "java", "JavaPeer.java"], root: root)
            _ = try jvmTool("jar", ["uf", provider.path, "-C", "java", "fixture"], root: root)

            let compiled = try compile("""
            import fixture.*
            import kotlin.coroutines.*

            class IntSink : Continuation<Int> {
                override val context: CoroutineContext get() = EmptyCoroutineContext
                override fun resumeWith(result: Result<Int>) { error("unexpected resume") }
            }

            class Done : Continuation<Unit> {
                override val context: CoroutineContext get() = EmptyCoroutineContext
                override fun resumeWith(result: Result<Unit>) {
                    result.getOrThrow()
                    println("done")
                }
            }

            fun main() {
                val sink = IntSink()
                println(explicit(5, sink))
                println(JavaPeer.explicit(5, sink))
                println(JavaPeer.twice(5))

                val gate = Gate()
                val work: suspend () -> Unit = {
                    val first = fast(n = 40)
                    println(first)
                    println(fast("ok"))
                    println(nullable(null))
                    println(nullable(7) ?: -1)
                    println(gate.getLabel())
                    val second = pause(gate)
                    println(first + second)
                    val third = gate.await()
                    println(first + second + third)
                }
                work.startCoroutine(Done())
                println("paused top-level")
                gate.release(1)
                println("paused member")
                gate.release(2)
            }
            """, root: root, mode: .jvmJar, classpath: [provider.path])
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", provider.path, "-d", "reference.jar"], root: root)
            let dependencies = ":" + provider.path + ":" + runtime
            let generated = try java(["-cp", root.appendingPathComponent("hello.jar").path + dependencies, "HelloKt"])
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + dependencies, "HelloKt"])
            #expect(generated.stderr.isEmpty)
            #expect(generated.stdout == reference.stdout)
            #expect(reference.stdout == "8\n9\n10\n41\nok!\nnull\n7\nready\npaused top-level\n42\npaused member\n44\ndone\n")
        }
    }

    @Test
    func externalKotlinSuspendFunctionTypesResolveAndRun() throws {
        try withWorkspace { root in
            try """
            package fixture

            class Widget

            suspend fun Widget.render(content: (Int, Int) -> Unit) {
                content(20, 22)
            }
            """.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
            let provider = root.appendingPathComponent("provider.jar")

            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(
                """
            import fixture.Widget
            import fixture.render
            import kotlin.coroutines.*

            class Done : Continuation<Unit> {
                override val context: CoroutineContext get() = EmptyCoroutineContext
                override fun resumeWith(result: Result<Unit>) {
                    result.getOrThrow()
                    println("done")
                }
            }

            fun main() {
                val work: suspend () -> Unit = {
                    Widget().render { left, right -> println(left + right) }
                }
                work.startCoroutine(Done())
            }
            """,
                root: root,
                expected: "42\ndone\n",
                classpath: [provider.path],
                runtimeClasspath: runtime.components(separatedBy: ":"),
                useJarLauncher: false
            )
        }
    }

    @Test
    func externalKotlinSuspendRequiresSuspendContext() throws {
        try withWorkspace { root in
            let provider = try externalSuspendProvider(root)
            let compiled = try compile("""
            import fixture.Gate
            import fixture.fast

            fun main() {
                println(fast(40))
                println(Gate().getLabel())
            }
            """, root: root, mode: .jvmJar, classpath: [provider.path])
            #expect(compiled.0 == 1)
            let codes = compiled.1.filter { $0.severity == .error }.map(\.code)
            #expect(codes == ["KSWIFTK-SEMA-0308", "KSWIFTK-SEMA-0308"])
        }
    }
}
#endif
