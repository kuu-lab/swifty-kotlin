#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func methodOwnerIndexPreservesDataClassAndDelegationBehavior(mode: EmitMode) throws {
        let source = """
        interface Box<T> { fun get(): T }
        data class Item(val id: Int, val label: String)
        class StringBox(val s: String) : Box<String> {
            override fun get(): String = s
        }
        class DelegatingBox(b: Box<String>) : Box<String> by b
        fun main() {
            val item = Item(1, "x")
            println(item.copy(id = 2).component2())
            println(StringBox("hello").get())
            println(DelegatingBox(StringBox("world")).get())
        }
        """
        try assertJVMOutput(source, expected: "x\nhello\nworld\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test
    func precompiledMonotonicTimeSourceLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.time.Duration
            import kotlin.time.TimeSource
            import kotlin.time.Duration.Companion.seconds

            fun main() {
                val mark = TimeSource.Monotonic.markNow()
                val later = mark + 2.seconds
                println(later - mark == 2.seconds)
                println(later > mark)
                println(mark.elapsedNow() >= Duration.ZERO)
                println((mark + Duration.INFINITE).elapsedNow().isNegative())
                val source: TimeSource = TimeSource.Monotonic
                println(source.markNow().hasPassedNow())
            }
            """
            try source.write(to: root.appendingPathComponent("MonotonicProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["MonotonicProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "MonotonicProbeKt"])
            #expect(run.stdout == String(repeating: "true\n", count: 5))
        }
    }
}

extension JVMBackendTests {
    @Test
    func multipleWhereUpperBoundsCompileAndRejectOutOfBoundArguments() throws {
        try withWorkspace { root in
            let validSource = """
            fun <T> size(value: T): Int where T : CharSequence, T : Comparable<T> = value.length + value.compareTo(value)
            fun main() { println(size("hello")) }
            """
            try runM11(validSource, expected: "5\n", mode: .jvmJar, root: root)

            let runtime = try m11Runtime()
            let output = root.appendingPathComponent("hello.jar")
            let bytecode = try jvmTool("javap", ["-v", "-p", "-classpath", output.path, "HelloKt"], root: root)
            #expect(bytecode.stdout.contains("<T::Ljava/lang/CharSequence;:Ljava/lang/Comparable<TT;>;>(TT;)I"))
            let previousOutput = try Data(contentsOf: output)
            let invalidSource = """
            fun <T> size(value: T): Int where T : CharSequence, T : Comparable<T> = value.length + value.compareTo(value)
            fun main() { println(size(42)) }
            """
            let invalid = try compile(invalidSource, root: root, mode: .jvmJar)
            #expect(invalid.0 == 1, "\(invalid.1.map(\.message))")
            #expect(!invalid.1.contains { $0.code == "KSWIFTK-JVM-0001" })
            #expect(!invalid.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
            #expect(try Data(contentsOf: output) == previousOutput)

            do {
                _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "invalid.jar"], root: root)
                Issue.record("kotlinc accepted an argument that does not satisfy the where bounds")
            } catch CommandRunnerError.nonZeroExit(let error) {
                #expect(error.stderr.contains("argument type mismatch"), "\(error.stderr)")
            }
        }
    }
}
#endif
