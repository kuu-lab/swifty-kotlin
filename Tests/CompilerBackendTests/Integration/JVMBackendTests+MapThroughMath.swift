#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledMapWithDefaultKeepsTheKotlinAbi() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val readOnly = mapOf("a" to 1, "b" to 2).withDefault { key -> key.length }
                println(readOnly.getValue("a"))
                println(readOnly.getValue("zzzz"))
                println(readOnly["zzzz"])
                println(readOnly.size)
                println(readOnly)

                val mutable = mutableMapOf("x" to 1).withDefault { 7 }
                println(mutable.getValue("q"))
                mutable["q"] = 9
                println(mutable.getValue("q"))
                println(mutable)

                val missing: Map<String, Int>? = null
                println(missing.orEmpty().size)
                println(readOnly.orEmpty().size)

                val delegated by emptyMap<String, Int>().withDefault { key -> key.length }
                println(delegated)
                var delegatedMutable by mutableMapOf<String, Int>().withDefault { 20 }
                println(delegatedMutable)
                delegatedMutable = 21
                println(delegatedMutable)

                val source = mutableMapOf("k" to 1)
                val readOnlySource: Map<String, Int> = source
                val guarded = readOnlySource.withDefault { 0 } as java.util.AbstractMap<String, Int>
                try { guarded.clear() } catch (e: UnsupportedOperationException) { println("clear rejected") }
                try { guarded.remove("k") } catch (e: UnsupportedOperationException) { println("remove rejected") }
                println(source.size)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "1\n4\nnull\n2\n{a=1, b=2}\n7\n9\n{x=1, q=9}\n0\n2\n9\n20\n21\nclear rejected\nremove rejected\n1\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmForLoopReadsMaterializedLongRangeFromRepositoryStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        let source = """
        fun main() {
            val range = Long.MAX_VALUE - 1L..Long.MAX_VALUE
            for (value in range) println(value)
            val empty = Long.MAX_VALUE..0L
            for (value in empty) error("empty range yielded " + value)
        }
        """
        try assertJVMOutput(source, expected: "9223372036854775806\n9223372036854775807\n", moduleName: "M22", inputName: "Main.kt", classpath: [stdlib.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibMathPowers(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        let source = """
        import kotlin.math.pow
        fun main() {
            println(2.0.pow(3.0)); println(2.0.pow(-3))
            println(4.0f.pow(0.5f)); println(2.0f.pow(-2))
            println((-2.0).pow(3)); println((-2.0f).pow(3))
            val invalid = (-2.0).pow(0.5)
            println(invalid != invalid)
            println(1.0 / (-0.0).pow(3)); println(1.0f / (-0.0f).pow(3))
            println(0.0.pow(0)); println(1.0.pow(2147483647))
        }
        """
        try assertJVMOutput(source, expected: "8.0\n0.125\n2.0\n0.25\n-8.0\n-8.0\ntrue\n-Infinity\n-Infinity\n1.0\n1.0\n", mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}
#endif
