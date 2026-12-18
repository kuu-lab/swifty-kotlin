#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func mapEntryToPairInlinesOnOwnAndOfficialRuntimes() throws {
        try runRuntimeParity("""
        fun main() {
            val values = linkedMapOf("a" to 1, "b" to 2)
            for (entry in values.entries) {
                println(entry.toPair())
            }
            val pair: Pair<String, Int> = values.entries.first().toPair()
            println(pair.first + pair.second)
            val nullable = mapOf<String?, Int?>(Pair(null, null))
            println(nullable.entries.first().toPair())
            val mutable = mutableMapOf("x" to 10)
            val entry = mutable.entries.first()
            entry.setValue(11)
            println(entry.toPair())
        }
        """, expected: "(a, 1)\n(b, 2)\na1\n(null, null)\n(x, 11)\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test
    func mapFilterPreservesIterationOrderAndTheInputMap() throws {
        let stdlib = try ownStdlibLibrary()
        let source = """
        fun main() {
            val items = linkedMapOf("one" to 1, "two" to 2, "three" to 3)
            println(items.filter { it.value % 2 != 0 }.keys.joinToString())
            println(items.filter { entry -> entry.key == "absent" }.isEmpty())
            println(items.toList().map { it.first }.joinToString())
        }
        """
        try assertJVMOutput(source, expected: "one, three\ntrue\none, two, three\n", moduleName: "M22", inputName: "Main.kt", classpath: [stdlib.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaGetOrDefaultBridgeReturnsDefaultForIncompatibleKey(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            class StringMap : MutableMap<String, String> by mutableMapOf() {
                override fun getOrDefault(key: String, defaultValue: String): String {
                    println("override:$key")
                    return "mapped:$key"
                }
            }
            """
            let compilation = try compile(source, root: root, mode: mode, classpath: runtime.components(separatedBy: ":"))
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let javaSource = """
            import java.util.Map;

            public final class JavaConsumer {
                public static void main(String[] args) {
                    Map map = new StringMap();
                    System.out.println(map.getOrDefault(123, "fallback"));
                    System.out.println(map.getOrDefault("present", "fallback"));
                }
            }
            """
            let javaFile = root.appendingPathComponent("JavaConsumer.java")
            try javaSource.write(to: javaFile, atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let javaClasspath = [artifact, runtime].joined(separator: ":")
            let javaCompilation = try javac(["--release", "8", "-cp", javaClasspath, "-d", root.path, javaFile.path])
            try #require(javaCompilation.exitCode == 0, "\(javaCompilation.stderr)")

            let execution = try java(["-cp", [artifact, root.path, runtime].joined(separator: ":"), "JavaConsumer"])
            #expect(execution.stdout == "fallback\noverride:present\nmapped:present\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mapForLoopEvaluatesIterableOnce(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            var calls = 0

            fun values(): Map<Int, Int> {
                calls += 1
                return mapOf(4 to 5, 6 to 7)
            }

            fun main() {
                var sum = 0
                for ((key, value) in values()) sum += key + value
                println(sum)
                println(calls)

                var entrySum = 0
                for (entry in values()) entrySum += entry.key + entry.value
                println(entrySum)
                println(calls)
            }
            """, expected: "22\n1\n22\n2\n", mode: mode, root: root)
        }
    }
}
#endif
