#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kotlinClasspathKeepsGenericMemberCallbackTypes() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let library = """
            package fixture
            class Box<T>(val value: T)
            fun words(): Box<List<String>> = Box(listOf("item"))
            fun count(): Box<Int> = Box(5)
            object Combining {
                fun <A, B, R> run(a: Box<A>, b: Box<B>, transform: (A, B) -> R): Box<R> =
                    Box(transform(a.value, b.value))
            }
            """
            try library.write(to: root.appendingPathComponent("Combining.kt"), atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["Combining.kt", "-jvm-target", "1.8", "-d", "dependency.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let dependency = root.appendingPathComponent("dependency.jar")
            let main = """
            import fixture.Combining
            import fixture.words
            import fixture.count
            fun main() {
                val result = Combining.run(words(), count()) { values, count ->
                    values.first() + count
                }
                println(result.value)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", main)], classpath: [dependency.path, stdlib.path], expected: "item5\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func genericSignedIntegerBoundsAcceptFittingConstants(mode: EmitMode) throws {
        try assertJVM("""
        fun <T : Byte> byteEcho(v: T): T = v
        fun <T : Short> shortEcho(v: T): T = v
        fun <T : Long> longEcho(v: T): T = v
        fun <T : Byte?> nullableEcho(v: T): T = v
        fun <T> identity(v: T): T = v
        fun pick(v: Int): Int = 1
        fun <T : Byte> pick(v: T): String = "generic"
        fun main() {
            println(byteEcho(127)); println(byteEcho(-128))
            println(shortEcho(32767)); println(shortEcho(-32768))
            println(longEcho(1)); println(nullableEcho(1)); println(identity(1)); println(pick(1))
        }
        """, "127\n-128\n32767\n-32768\n1\n1\n1\n1\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test
    func importedGenericSuspendExtensionsPreserveReceiverAndResultTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture

            class Box<T>(val value: T)
            fun strings(): Box<String> = Box("value")
            fun numbers(): Box<Long> = Box(41L)
            suspend fun <T> Box<T>.read(): T = value
            suspend fun <T> Box<T>.missing(): T? = null
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import fixture.*
            import kotlin.coroutines.*

            class Done : Continuation<Unit> {
                override val context: CoroutineContext get() = EmptyCoroutineContext
                override fun resumeWith(result: Result<Unit>) { result.getOrThrow() }
            }

            fun main() {
                val work: suspend () -> Unit = {
                    val text: String = strings().read()
                    println(text.length)
                    println(numbers().read() + 1L)
                    println(strings().missing() ?: "missing")
                }
                work.startCoroutine(Done())
            }
            """
            let classpath = [library.path, own.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "5\n42\nmissing\n")
        }
    }
}
#endif
