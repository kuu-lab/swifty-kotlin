#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func mutableListReplaceAllMatchesKotlinAndJavaConsumers() throws {
        let mode: EmitMode = .jvmClass
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let expected = """
[2, 3, 4]
[3, 1, 2]
[30, 10, 20]
empty=[] visited=0
15
[31, 10, 20]
""" + "\n"
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            try assertJVMOutputInWorkspace(
                """
            import java.util.function.UnaryOperator

            interface Own : MutableList<Int> {
                fun replaceAll(operation: UnaryOperator<Int>)
            }

            interface Overridden : MutableList<Int> {
                override fun replaceAll(operation: UnaryOperator<Int>)
            }

            fun MutableList<Int>.replaceAll(transform: (Int) -> Int) {
                this[0] = transform(this[0]) + 100
            }

            fun MutableList<Int>.replaceAll(offset: Int) {
                this[0] = this[0] + offset
            }

            fun viaOperator(values: MutableList<Int>, operation: UnaryOperator<Int>) {
                values.replaceAll(operation)
            }

            fun viaFunction(values: MutableList<Int>, transform: (Int) -> Int) {
                values.replaceAll(transform)
                values.replaceAll(5)
            }

            fun failOnThird(values: MutableList<Int>) {
                values.replaceAll {
                    if (it == 3) throw IllegalStateException("third")
                    it * 10
                }
            }

            fun newNumbers(): MutableList<Int> = mutableListOf(1, 2, 3)

            fun incrementNumbers(values: MutableList<Int>) {
                values.replaceAll { it + 1 }
            }

            fun main() {
                val values = mutableListOf(1, 2, 3)
                values.replaceAll { it + 1 }
                println(values)

                val calls = mutableListOf<Int>()
                val ordered = mutableListOf(3, 1, 2)
                ordered.replaceAll {
                    calls.add(it)
                    it * 10
                }
                println(calls)
                println(ordered)

                val empty = mutableListOf<Int>()
                var visited = 0
                empty.replaceAll {
                    visited += 1
                    it + 1
                }
                println("empty=$empty visited=$visited")

                ordered.add(1, 15)
                ordered[0] = 31
                println(ordered.removeAt(1))
                println(ordered)
            }
            """,
                root: root,
                expected: expected,
                mode: .jvmClass,
                classpath: [library.path],
                useJarLauncher: false
            )

            let javaConsumer = root.appendingPathComponent("MutableListReplaceAllJavaConsumer.java")
            try """
            import java.util.ArrayList;
            import java.util.Arrays;
            import java.util.Collections;
            import java.util.LinkedList;
            import java.util.List;
            import java.util.function.UnaryOperator;

            public final class MutableListReplaceAllJavaConsumer {
                static final class Tracking extends ArrayList<Integer> {
                    int calls;
                    Tracking() { super(Arrays.asList(3, 1, 2)); }
                    @Override public void replaceAll(UnaryOperator<Integer> op) {
                        calls++;
                        super.replaceAll(op);
                    }
                }

                public static void main(String[] args) {
                    List<Integer> values = HelloKt.newNumbers();
                    HelloKt.incrementNumbers(values);
                    values.replaceAll(value -> value * 2);
                    System.out.println(values);

                    Tracking tracking = new Tracking();
                    HelloKt.incrementNumbers(tracking);
                    HelloKt.viaOperator(tracking, x -> x + 10);
                    HelloKt.viaFunction(tracking, x -> x * 2);
                    System.out.println(tracking + " calls=" + tracking.calls);

                    List<Integer> fixed = Arrays.asList(1, 2, 3);
                    HelloKt.incrementNumbers(fixed);
                    System.out.println(fixed);
                    try {
                        HelloKt.incrementNumbers(Collections.unmodifiableList(Collections.emptyList()));
                        throw new AssertionError("expected an unmodifiable list");
                    } catch (UnsupportedOperationException expected) {
                        System.out.println("immutable");
                    }

                    List<Integer> failed = new LinkedList<>(Arrays.asList(1, 2, 3, 4));
                    try {
                        HelloKt.failOnThird(failed);
                    } catch (IllegalStateException failure) {
                        System.out.println(failure.getMessage() + " " + failed);
                    }
                }
            }
            """.write(to: javaConsumer, atomically: true, encoding: .utf8)
            let javaExpected = """
            [4, 6, 8]
            [33, 24, 26] calls=3
            [2, 3, 4]
            immutable
            third [10, 20, 3, 4]

            """
            let javaClasspath = artifact + ":" + library.path
            let javaCompile = try javac(["-cp", javaClasspath, "-d", root.path, javaConsumer.path])
            try #require(javaCompile.exitCode == 0, "\(javaCompile.stderr)")
            let javaExecution = try java(["-Xverify:all", "-cp", javaClasspath + ":" + root.path, "MutableListReplaceAllJavaConsumer"])
            #expect(javaExecution.exitCode == 0)
            #expect(javaExecution.stdout == javaExpected)
            #expect(javaExecution.stderr.isEmpty)

            let referenceCompile = try jvmTool("kotlinc", ["hello.kt", "-d", "reference.jar"], root: root)
            try #require(referenceCompile.exitCode == 0, "\(referenceCompile.stderr)")
            let runtime = try m11Runtime()
            let referenceArtifact = root.appendingPathComponent("reference.jar").path
            let referenceExecution = try java(["-cp", referenceArtifact + ":" + runtime, "HelloKt"])
            #expect(referenceExecution.stdout == expected)
            #expect(referenceExecution.stderr.isEmpty)

            let referenceJavaClasspath = referenceArtifact + ":" + runtime
            let referenceJavaCompile = try javac(["-cp", referenceJavaClasspath, "-d", root.path, javaConsumer.path])
            try #require(referenceJavaCompile.exitCode == 0, "\(referenceJavaCompile.stderr)")
            let referenceJavaExecution = try java(["-Xverify:all", "-cp", referenceJavaClasspath + ":" + root.path, "MutableListReplaceAllJavaConsumer"])
            #expect(referenceJavaExecution.exitCode == 0)
            #expect(referenceJavaExecution.stdout == javaExpected)
            #expect(referenceJavaExecution.stderr.isEmpty)
        }
    }

    @Test
    func mutableListReplaceAllRejectsReadOnlyListAndNamedArguments() throws {
        let library = try ownStdlibRuntime()
        let source = """
        fun invalid(values: MutableList<Int>, source: List<Int>) {
            values.replaceAll(transform = { it + 1 })
            values.replaceAll(operator = { it + 1 })
            source.replaceAll { it + 1 }
        }
        """
        try assertJVMDiagnostics(
            source,
            expectedDiagnostics: [.error("KSWIFTK-SEMA-0002", count: 2), .error("KSWIFTK-SEMA-0024")],
            forbidICE: true, classpath: [library.path]
        )
    }
}
#endif
