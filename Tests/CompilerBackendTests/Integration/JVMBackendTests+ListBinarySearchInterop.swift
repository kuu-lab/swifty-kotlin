#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func listBinarySearchMatchesKotlincAndJavaConsumer() throws {
        let source = """
        fun search(values: List<Int>, key: Int): Int = values.binarySearch(key)

        fun main() {
            val values = listOf(1, 3, 5, 7)
            println(search(listOf(1, 3, 5), 3))
            println(values.binarySearch(4))
            println(emptyList<Int>().binarySearch(3))
            println(values.binarySearch { it - 7 })
            println(values.binarySearch(5, 2, 4))
            println(values.binarySearch(3, 2, 4))
            println(values.binarySearch(6, fromIndex = 1, toIndex = 3))

            val natural = Comparator<Int> { a, b -> a.compareTo(b) }
            println(values.binarySearch(5, natural))
            println(values.binarySearch(5, natural, fromIndex = 2, toIndex = 4))
            println(emptyList<Int>().binarySearch(4, 0, 0))
            println(values.binarySearch(100, 4, 4))

            try {
                values.binarySearch(3, 3, 2)
                println("range-order:accepted")
            } catch (error: IllegalArgumentException) {
                println("range-order:IllegalArgumentException")
            }
            try {
                values.binarySearch(3, -1, 2)
                println("negative-start:accepted")
            } catch (error: IndexOutOfBoundsException) {
                println("negative-start:IndexOutOfBoundsException")
            }
            try {
                values.binarySearch(3, 0, 5)
                println("past-end:accepted")
            } catch (error: IndexOutOfBoundsException) {
                println("past-end:IndexOutOfBoundsException")
            }
        }
        """
        let expected = """
        1
        -3
        -1
        3
        2
        -3
        -4
        2
        2
        -1
        -5
        range-order:IllegalArgumentException
        negative-start:IndexOutOfBoundsException
        past-end:IndexOutOfBoundsException

        """

        try withWorkspace { root in
            let runtime = try m11Runtime()
            let runtimeEntries = runtime.components(separatedBy: ":")
            let app = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "app.jar",
                classpath: runtimeEntries
            )
            try #require(app.1 == 0, "KSwiftK diagnostics: \(app.2.map(\.message))")
            let candidate = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
            #expect(candidate.stdout == expected)
            #expect(candidate.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["Main.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "MainKt"])
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)

            let javaConsumer = """
            public final class JavaConsumer {
                public static void main(String[] args) {
                    java.util.List<Integer> values = java.util.Arrays.asList(1, 3, 5);
                    System.out.println(MainKt.search(values, 3));
                }
            }
            """
            try javaConsumer.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", app.0.path + ":" + runtime, "JavaConsumer.java"], root: root)
            let consumer = try java(["-cp", root.path + ":" + app.0.path + ":" + runtime, "JavaConsumer"])
            #expect(consumer.stdout == "1\n")
            #expect(consumer.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledListBinarySearchUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val list = listOf(null, 2, 4, 6)
                println(list.binarySearch(null))
                println(list.binarySearch(4))
                println(list.binarySearch(3))
                println(list.binarySearch(2, fromIndex = 2))
                println(list.binarySearch(6, toIndex = 3))
                println(emptyList<Int>().binarySearch(1))
                try { list.binarySearch(4, 3, 1) }
                catch (_: IllegalArgumentException) { println("reversed") }
                try { list.binarySearch(4, -1) }
                catch (_: IndexOutOfBoundsException) { println("negative") }
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let official = try java(["-cp", app.path + ":" + m11Runtime(), "ProbeKt"])
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "0\n2\n-3\n-3\n-4\n-1\nreversed\nnegative\n")
            #expect(candidate.stdout == official.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func listBinarySearchCallbackRunsWithRepositoryStdlib() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val values = listOf(1, 3, 5, 7)
                println(values.binarySearch { it.compareTo(5) })
                println(values.binarySearch(1, 3) { it.compareTo(4) })
                println(values.binarySearch(fromIndex = 2) { it.compareTo(1) })
                println(values.binarySearch(2, 2) { error("empty range") })
                try {
                    values.binarySearch(3, 2) { error("invalid range") }
                } catch (_: IllegalArgumentException) {
                    println("reversed")
                }
                try {
                    values.binarySearch(-1) { error("invalid range") }
                } catch (_: IndexOutOfBoundsException) {
                    println("out of bounds")
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.stdout == "2\n-3\n-3\n-3\nreversed\nout of bounds\n")
            #expect(result.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledListAndIterableIndexOfUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            public final class SearchProbe {
                public static void main(String[] args) {
                    java.util.List<String> list = java.util.Arrays.asList("first", null, "first");
                    System.out.println(kotlin.collections.CollectionsKt.indexOf(list, "first"));
                    System.out.println(kotlin.collections.CollectionsKt.indexOf(list, null));
                    Iterable<String> iterable = list::iterator;
                    System.out.println(kotlin.collections.CollectionsKt.indexOf(iterable, "missing"));
                    System.out.println(kotlin.collections.CollectionsKt.indexOf(iterable, null));
                }
            }
            """.write(to: root.appendingPathComponent("SearchProbe.java"), atomically: true, encoding: .utf8)
            let reference = try m11Runtime()
            let compiled = try jvmTool("javac", ["-cp", reference, "SearchProbe.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let official = try java(["-cp", root.path + ":" + reference, "SearchProbe"])
            let candidate = try java(["-cp", root.path + ":" + stdlib.path, "SearchProbe"])
            #expect(candidate.stdout == "0\n1\n-1\n1\n")
            #expect(candidate.stdout == official.stdout)
        }
    }
}
#endif
