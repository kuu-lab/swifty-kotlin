#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func arrayAsIterableLinksAgainstOwnStdlibAndReadsLiveArrayValues() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            fun main() {
                val array = arrayOf<String?>("first", null)
                val iterable = array.asIterable()
                println(iterable is List<*>)
                println(iterable.joinToString(","))
                val iterator = iterable.iterator()
                array[0] = "updated"
                println(iterator.next())
                println(iterable.joinToString(","))
                println(emptyArray<String>().asIterable().iterator().hasNext())
            }
            """
            try source.write(to: root.appendingPathComponent("IterableProbe.kt"), atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["IterableProbe.kt", "-d", artifact.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", artifact.path + ":" + official, "IterableProbeKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let precompiled = try java(["-Xverify:all", "-cp", artifact.path + ":" + own.path, "IterableProbeKt"])
            #expect(precompiled.stdout == reference.stdout)

            try assertJVMOutputInWorkspace(source, root: root, expected: reference.stdout, moduleName: "M22", inputName: "IterableProbe.kt", classpath: [own.path], mainClass: "IterableProbeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func arrayAsListLinksAgainstOwnStdlibAndSharesStorage() throws {
        try runRuntimeParity("""
        fun main() {
            println(emptyArray<String>().asList())
            val array = arrayOf<String?>("first", null)
            val view = array.asList()
            println(view)
            array[0] = "second"
            println(view)
            val mutableView = view as MutableList<String?>
            mutableView[1] = "third"
            println(array[1])
            try {
                mutableView.add("extra")
            } catch (_: UnsupportedOperationException) {
                println("fixed size")
            }
        }
        """, expected: "[]\n[first, null]\n[second, null]\nthird\nfixed size\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test
    func precompiledArrayContainsLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            data class Entry(val key: Int)
            fun main() {
                val entries = arrayOf(Entry(1), null, Entry(2))
                println(Entry(2) in entries)
                println(Entry(3) in entries)
                println(null in entries)
                println(null in emptyArray<Entry?>())
            }
            """
            try source.write(to: root.appendingPathComponent("ArrayProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["ArrayProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "ArrayProbeKt"])
            #expect(run.stdout == "true\nfalse\ntrue\nfalse\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmArrayFindReturnsFirstMatchAndStopsInvokingPredicate() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel { BLOG, VIDEO, PODCAST }
        fun main() {
            var calls = 0
            println(Channel.values().find { calls += 1; it == Channel.VIDEO })
            println(calls)
            println(Channel.values().find { false })
            println(emptyArray<Channel>().find { error("Called on an empty array") })
            println(arrayOf<String?>(null, "next").find { it != null })
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\n2\nnull\nnull\nnext\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func arrayOfArraysFlattenLinksAgainstOwnStdlib() throws {
        try runRuntimeParity("""
        fun main() {
            println(arrayOf(arrayOf(1, 2), arrayOf(3)).flatten())
            println(arrayOf(arrayOf(1), arrayOf(2, 3), arrayOf(4, 5, 6)).flatten())
            println(arrayOf(arrayOf("a", "b"), arrayOf("c")).flatten())
            println(arrayOf<Array<Int>>().flatten())
            println(arrayOf(arrayOf<Int>(), arrayOf(1)).flatten())
            println(arrayOf(arrayOf(1, 2), arrayOf<Int>(), arrayOf(3)).flatten())
        }
        """, expected: "[1, 2, 3]\n[1, 2, 3, 4, 5, 6]\n[a, b, c]\n[]\n[1]\n[1, 2, 3]\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test
    func precompiledArrayIteratorUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val source = arrayOf<String?>("first", null)
                val iterator = source.iterator()
                source[0] = "updated"
                println(iterator.hasNext())
                println(iterator.next())
                println(iterator.next())
                println(iterator.hasNext())
                repeat(2) {
                    try {
                        iterator.next()
                    } catch (error: NoSuchElementException) {
                        println(error.javaClass.simpleName)
                    }
                }
                println(emptyArray<String>().iterator().hasNext())
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let bytecode = try javap(["-c", "-cp", app.path, "ProbeKt"])
            #expect(bytecode.stdout.contains("kotlin/jvm/internal/ArrayIteratorKt.iterator"))
            let official = try java(["-cp", app.path + ":" + m11Runtime(), "ProbeKt"])
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "true\nupdated\nnull\nfalse\nNoSuchElementException\nNoSuchElementException\nfalse\n")
            #expect(candidate.stdout == official.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledArrayLastIndexLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                println(longArrayOf(4L, 5L).lastIndex)
                println(longArrayOf().lastIndex)
                println(floatArrayOf(1f, 2f, 3f).lastIndex)
                println(floatArrayOf().lastIndex)
            }
            """
            try source.write(to: root.appendingPathComponent("Indices.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Indices.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "IndicesKt"])
            #expect(run.stdout == "1\n-1\n2\n-1\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func arrayIndexOfFirstMatchesBoundaries() throws {
        let source = """
        fun main() {
            val maze = arrayOf(charArrayOf('S', '.'))
            println(maze.indexOfFirst { 'S' in it })

            val emptyCalls = intArrayOf(0)
            println(emptyArray<Int>().indexOfFirst { emptyCalls[0]++; true })
            println(emptyCalls[0])

            val noMatchCalls = intArrayOf(0)
            println(arrayOf(1, 2, 3).indexOfFirst { noMatchCalls[0]++; it == 4 })
            println(noMatchCalls[0])

            val firstCalls = intArrayOf(0)
            println(arrayOf(4, 5, 6).indexOfFirst { firstCalls[0]++; it == 4 })
            println(firstCalls[0])

            val middleCalls = intArrayOf(0)
            println(arrayOf(4, 5, 6).indexOfFirst { middleCalls[0]++; it == 5 })
            println(middleCalls[0])

            val lastCalls = intArrayOf(0)
            println(arrayOf(4, 5, 6).indexOfFirst { lastCalls[0]++; it == 6 })
            println(lastCalls[0])

            val covariant: Array<out String> = arrayOf("a", "b")
            println(covariant.indexOfFirst { it == "b" })
        }
        """
        try assertJVMOutput(source, expected: "0\n-1\n0\n-1\n3\n0\n1\n1\n2\n2\n3\n1\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }

    @Test
    func arrayIndexOfFirstRunsFromBundledJvmStdlibJar() throws {
        try withWorkspace { root in
            let library = try ownStdlibLibrary()
            try """
            import kotlin.jvm.functions.Function1;
            import kotlin.collections.CollectionsKt;

            public class ArrayIndexOfFirstConsumer {
                public static void main(String[] args) {
                    char[][] maze = new char[][] {{'S', '.'}};
                    Function1<char[], Boolean> startsAtS = row -> row[0] == 'S';
                    System.out.println(CollectionsKt.indexOfFirst(maze, startsAtS));

                    int[] calls = {0};
                    Function1<Integer, Boolean> matchesSecond = value -> {
                        calls[0]++;
                        return value == 2;
                    };
                    System.out.println(CollectionsKt.indexOfFirst(new Integer[] {1, 2, 3}, matchesSecond));
                    System.out.println(calls[0]);
                }
            }
            """.write(to: root.appendingPathComponent("ArrayIndexOfFirstConsumer.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["-cp", library.path, "ArrayIndexOfFirstConsumer.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "ArrayIndexOfFirstConsumer"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "0\n1\n2\n")
            #expect(result.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledJoinToUsesOwnStdlibAndRetainsTheBuffer() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val buffer = StringBuilder("before ")
                val joined = listOf(1, 2, 3).joinTo(buffer, prefix = "[", postfix = "]", limit = 1) { "n" + it }
                println(joined === buffer)
                println(joined)
                println(listOf(null, 'x').joinTo(StringBuilder()))
                println(emptyList<Int>().joinTo(StringBuilder(), prefix = "<", postfix = ">"))
            }
            """
            try source.write(to: root.appendingPathComponent("JoinToProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["JoinToProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "JoinToProbeKt"])
            #expect(run.stdout == "true\nbefore [n1, ...]\nnull, x\n<>\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func collectionLastMatchingElementResolvesThroughDeclarations() throws {
        let source = """
        class Bag(val items: List<String>) : Iterable<String> {
            override fun iterator(): Iterator<String> = items.iterator()
        }
        fun main() {
            val offset = 1
            val list = listOf(3, 8, 5, 10, 7)
            println(list.lastOrNull { it + offset > 6 && it < 10 })
            println(list.findLast { it % 2 == 0 && it > offset })
            val set = setOf("x", "yy", "zzz")
            println(set.lastOrNull { it.length < 3 })
            println(set.findLast { it.startsWith("y") })
            val items: Iterable<Int> = setOf(4, 5, 6)
            println(items.lastOrNull { it < 6 })
            println(Bag(listOf("p", "q", "r")).findLast { it != "r" })
            val seq = sequenceOf(1, 2, 3, 4)
            println(seq.lastOrNull { it < 3 })
            println(seq.findLast { it % 2 == 1 })
            println(emptyList<Int>().lastOrNull { it > 0 })
            val findLastRef: (List<Int>, (Int) -> Boolean) -> Int? = List<Int>::findLast
            println(findLastRef(list) { it < 8 })
            val lastOrNullRef: (Iterable<Int>, (Int) -> Boolean) -> Int? = Iterable<Int>::lastOrNull
            println(lastOrNullRef(items) { it > 0 })
        }
        """
        try assertJVMOutput(
            source,
            expected: "7\n10\nyy\nyy\n5\nq\n2\n3\nnull\n7\n6\n",
            moduleName: "CollectionLastMatch",
            inputName: "Main.kt",
            mainClass: "MainKt",
            useJarLauncher: false,
            javaOptions: ["-Xverify:all"]
        )
    }
}

extension JVMBackendTests {
    @Test
    func precompiledMutableListIteratorLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            class Cursor(source: MutableListIterator<Int>) : MutableListIterator<Int> by source
            class Entry(override val key: Int, private var stored: Int) : MutableMap.MutableEntry<Int, Int> {
                override val value: Int get() = stored
                override fun setValue(newValue: Int): Int {
                    val previous = stored
                    stored = newValue
                    return previous
                }
            }
            fun main() {
                val numbers = java.util.ArrayList<Int>()
                numbers.add(10)
                val cursor = Cursor(numbers.listIterator())
                println(cursor.next())
                cursor.set(20)
                println(numbers[0])
                println(Entry(1, 3).setValue(4))
                println(Cursor::class.java.interfaces.map { it.name }.sorted().joinToString())
                println(Entry::class.java.interfaces.map { it.name }.sorted().joinToString())
            }
            """
            try source.write(to: root.appendingPathComponent("MarkerProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["MarkerProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let args = ["-Xverify:all", "-cp"]
            let reference = try java(args + [app.path + ":" + (try m11Runtime()), "MarkerProbeKt"])
            let run = try java(args + [app.path + ":" + stdlib.path, "MarkerProbeKt"])
            #expect(run.stdout == reference.stdout)
            #expect(run.stdout.contains("kotlin.jvm.internal.markers.KMutableListIterator"))
            #expect(run.stdout.contains("kotlin.jvm.internal.markers.KMutableMap$Entry"))
        }
    }
}

extension JVMBackendTests {
    @Test
    func iterableFlattenIsAvailableInOwnStdlibJarAndJava() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun <T> flattenGeneric(values: Iterable<Iterable<T>>): List<T> = values.flatten()

            fun main() {
                println(listOf(listOf(1), listOf(2, 3)).flatten())
                println(flattenGeneric(listOf(emptyList<Int>(), listOf(4), emptyList(), listOf(5, 6))))
                println(flattenGeneric(listOf(emptyList<String>(), listOf("x"))))
            }
            """#
            let app = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [library.path])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let kotlin = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(kotlin.stdout == "[1, 2, 3]\n[4, 5, 6]\n[x]\n")
            #expect(kotlin.stderr.isEmpty)
            let appBytecode = try javap(["-classpath", app.0.path + ":" + library.path, "-c", "MainKt"])
            #expect(appBytecode.stdout.contains("kotlin/collections/CollectionsKt.flatten"))

            let abi = try javap(["-classpath", library.path, "-p", "-s", "-v", "kotlin.collections.CollectionsKt"])
            try #require(abi.stdout.contains("flatten("), "CollectionsKt flatten ABI is missing")
            let flattenMethod = abi.stdout.components(separatedBy: "\n\n").first { $0.contains("flatten(") } ?? ""
            #expect(flattenMethod.contains("Signature:"))
            #expect(abi.stdout.contains("kotlin.Metadata"))

            let javaSource = #"""
            import java.util.Arrays;
            import java.util.Collections;
            import java.util.List;
            import kotlin.collections.CollectionsKt;

            public class JavaConsumer {
                public static void main(String[] args) {
                    kotlin.Metadata metadata = CollectionsKt.class.getAnnotation(kotlin.Metadata.class);
                    if (metadata == null || !Arrays.asList(metadata.d2()).contains("flatten")) {
                        throw new AssertionError("flatten is missing from Kotlin metadata");
                    }
                    try {
                        java.lang.reflect.Method flatten = CollectionsKt.class.getMethod("flatten", Iterable.class);
                        java.lang.reflect.Type receiverType = flatten.getGenericParameterTypes()[0];
                        if (!(receiverType instanceof java.lang.reflect.ParameterizedType)
                            || !receiverType.getTypeName().contains("T")) {
                            throw new AssertionError("flatten is missing its generic JVM signature");
                        }
                    } catch (NoSuchMethodException exception) {
                        throw new AssertionError(exception);
                    }
                    List<List<Integer>> values = Arrays.asList(
                        Arrays.asList(1), Collections.<Integer>emptyList(), Arrays.asList(2, 3)
                    );
                    List<Integer> flattened = CollectionsKt.flatten(values);
                    System.out.println(flattened);
                }
            }
            """#
            try javaSource.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            let javaCompiled = try jvmTool("javac", ["--release", "8", "-Xlint:unchecked", "-Xlint:-options", "-Werror", "-classpath", library.path, "JavaConsumer.java"], root: root)
            try #require(javaCompiled.exitCode == 0, "\(javaCompiled.stderr)")
            let javaConsumer = try java(["-cp", root.path + ":" + library.path, "JavaConsumer"])
            #expect(javaConsumer.stdout == "[1, 2, 3]\n")
            #expect(javaConsumer.stderr.isEmpty)

            let invalid = try m22Build(
                root: root,
                sources: [("Invalid.kt", "fun invalidFlatten(): List<Int> = listOf(1).flatten()")],
                name: "invalid.jar",
                classpath: [library.path]
            )
            #expect(invalid.1 != 0)
            #expect(invalid.2.contains { $0.code == "KSWIFTK-SEMA-0002" })
        }
    }
}

extension JVMBackendTests {
    @Test
    func iterableRunningReduceMatchesKotlincForJavaConsumer() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let runtimeEntries = runtime.components(separatedBy: ":")
            let source = #"""
            package demo

            fun runningReduceValues(): List<Int> {
                val values: Iterable<Int> = listOf(1, 2, 3)
                return values.runningReduce { accumulator, element -> accumulator + element }
            }

            fun runningReduceEmpty(): List<Int> {
                val values: Iterable<Int> = emptyList()
                return values.runningReduce { accumulator, element -> accumulator + element }
            }

            fun runningReduceSingleton(): List<Int> {
                val values: Iterable<Int> = listOf(42)
                return values.runningReduce { accumulator, element -> accumulator + element }
            }

            fun runningReduceOrder(): List<Int> {
                val calls = mutableListOf<String>()
                val values: Iterable<Int> = listOf(1, 2, 3)
                val result = values.runningReduce { accumulator, element ->
                    calls.add("$accumulator:$element")
                    accumulator + element
                }
                println(calls)
                return result
            }

            fun main() {
                println(listOf(1, 2, 3).runningReduce { a, b -> a + b })
            }
            """#
            let compiled = try compile(source, root: root, mode: .jvmJar, classpath: runtimeEntries)
            let diagnostics = compiled.1.map(\.message)
            try #require(compiled.0 == 0, "\(diagnostics)")
            let artifact = root.appendingPathComponent("hello.jar").path

            let consumer = #"""
            public class JavaConsumer {
                public static void main(String[] args) {
                    demo.HelloKt.main();
                    System.out.println(demo.HelloKt.runningReduceEmpty());
                    System.out.println(demo.HelloKt.runningReduceSingleton());
                    System.out.println(demo.HelloKt.runningReduceOrder());
                }
            }
            """#
            try consumer.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", artifact + ":" + runtime, "JavaConsumer.java"], root: root)
            let classpath = root.path + ":" + artifact + ":" + runtime
            let candidate = try java(["-cp", classpath, "JavaConsumer"])

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.path + ":" + root.appendingPathComponent("reference.jar").path + ":" + runtime, "JavaConsumer"])
            let expected = "[1, 3, 6]\n[]\n[42]\n[1:2, 3:3]\n[1, 3, 6]\n"
            #expect(candidate.stdout == expected)
            #expect(candidate.stderr.isEmpty)
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }

    @Test
    func iterableRunningReduceRejectsNonIterableReceiver() throws {
        try withWorkspace { root in
            let source = "fun main() { (42).runningReduce { left, right -> left + right } }"
            let rejected = try compile(source, root: root, mode: .jvmJar)
            #expect(rejected.0 != 0)
            #expect(rejected.1.contains { $0.message.contains("runningReduce") }, "\(rejected.1.map(\.message))")
            #expect(!rejected.1.contains { $0.message.contains("Unsupported JVM collection member: runningReduce") })
        }
    }
}
#endif
