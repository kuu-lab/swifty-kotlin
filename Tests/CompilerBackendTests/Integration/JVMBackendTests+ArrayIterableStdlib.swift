#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
}

extension JVMBackendTests {
}

extension JVMBackendTests {
}

extension JVMBackendTests {
}

extension JVMBackendTests {
}

extension JVMBackendTests {
}

extension JVMBackendTests {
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
}

extension JVMBackendTests {
}

extension JVMBackendTests {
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
