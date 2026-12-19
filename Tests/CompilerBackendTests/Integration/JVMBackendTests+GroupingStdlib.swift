#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func groupingByEachCountRunsAgainstOfficialRuntimeAndJavaConsumer() throws {
        let source = #"""
        fun repeatedKeyCounts(): Map<String, Int> =
            listOf("a", "b", "a").groupingBy { it }.eachCount()

        fun main() {
            println(repeatedKeyCounts())
            println(emptyList<String>().groupingBy { it }.eachCount())

            val calls = mutableListOf<String>()
            val grouping = listOf("b", "a", "b").groupingBy {
                calls.add("key:$it")
                it
            }
            println(calls.size)
            println(grouping.eachCount())
            println(calls.joinToString("|"))
        }
        """#
        let expected = "{a=2, b=1}\n{}\n0\n{b=2, a=1}\nkey:b|key:a|key:b\n"

        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: .jvmJar)
            let diagnostics = compiled.1.map(\.message).joined(separator: "\n")
            try #require(compiled.0 == 0, "\(diagnostics)")

            let runtime = try m11Runtime()
            let artifact = root.appendingPathComponent("hello.jar").path
            let generated = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(generated.stdout == expected)
            #expect(generated.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.stdout == generated.stdout)
            #expect(reference.stderr.isEmpty)

            let javaConsumer = #"""
            import java.util.Map;

            public final class JavaConsumer {
                public static void main(String[] args) {
                    Map<String, Integer> counts = HelloKt.repeatedKeyCounts();
                    if (!"{a=2, b=1}".equals(counts.toString())) {
                        throw new AssertionError(counts);
                    }
                    System.out.println(counts);
                }
            }
            """#
            try javaConsumer.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            let javaSource = root.appendingPathComponent("JavaConsumer.java").path
            let javaCompiled = try javac(["-cp", artifact + ":" + runtime, "-d", root.path, javaSource])
            try #require(javaCompiled.exitCode == 0, "\(javaCompiled.stderr)")
            let javaExecution = try java(["-cp", root.path + ":" + artifact + ":" + runtime, "JavaConsumer"])
            #expect(javaExecution.stdout == "{a=2, b=1}\n")
            #expect(javaExecution.stderr.isEmpty)
        }
    }

    @Test
    func groupingByRejectsNonIterableReceiver() throws {
        try assertJVMDiagnostics("fun main() { (3).groupingBy { it } }", messageContains: "Unresolved member function 'groupingBy'")
    }
}

extension JVMBackendTests {
    @Test
    func groupingByFoldToInlinesAndSupportsNonLocalReturn() throws {
        let source = #"""
        fun valueTotal(values: List<String>): Int {
            values.groupingBy { it.length }.foldTo(mutableMapOf<Int, Int>(), 0) { accumulator, value ->
                if (value.isEmpty()) return -1
                accumulator + value.length
            }
            return 0
        }

        fun selectorTotal(values: List<String>): Int {
            values.groupingBy { it.length }.foldTo(
                mutableMapOf<Int, Int>(),
                { _, value -> if (value == "stop") return -2; value.length },
                { _, accumulator, value -> accumulator + value.length }
            )
            return 0
        }

        fun main() {
            val grouping = listOf("apple", "banana", "avocado", "blueberry", "cherry")
                .groupingBy { it.substring(0, 1) }

            val valueDestination = mutableMapOf("z" to 100)
            val valueFolded = grouping.foldTo(valueDestination, 0) { accumulator, element ->
                accumulator + element.length
            }
            println(valueFolded)
            println(valueFolded === valueDestination)

            val selectorDestination = mutableMapOf("z" to 100, "a" to 1)
            println(
                grouping.foldTo(
                    selectorDestination,
                    { key, element -> key.length + element.length },
                    { key, accumulator, element -> accumulator + key.length + element.length }
                )
            )

            println(valueTotal(listOf("a", "", "b")))
            println(valueTotal(listOf("a", "b")))
            println(selectorTotal(listOf("a", "stop")))
            println(selectorTotal(listOf("a", "b")))
        }
        """#
        let expected = "{z=100, a=12, b=15, c=6}\ntrue\n{z=100, a=15, b=24, c=14}\n-1\n0\n-2\n0\n"

        try withWorkspace { root in
            let compiled = try compile(source, root: root, mode: .jvmJar)
            let diagnostics = compiled.1.map(\.message).joined(separator: "\n")
            try #require(compiled.0 == 0, "\(diagnostics)")

            let runtime = try m11Runtime()
            let artifact = root.appendingPathComponent("hello.jar").path
            let generated = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(generated.stdout == expected)
            #expect(generated.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.stdout == generated.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }
}
#endif
