#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func intRangeUntilExpressionsMatchKotlinAndExposeJavaAbi() throws {
        let mode: EmitMode = .jvmClass
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            try assertJVMOutputInWorkspace(
                """
            fun intRangeUntil(): IntRange = 1..<4
            fun main() {
                println((1..<4).toList())
                println((3..<3).isEmpty())
                println((4..<3).isEmpty())
                println((Int.MIN_VALUE..<Int.MIN_VALUE + 1).toList())
                println((Int.MAX_VALUE - 1..<Int.MAX_VALUE).toList())
                println((1..<Int.MIN_VALUE).isEmpty())
                println((Int.MAX_VALUE..<Int.MAX_VALUE).isEmpty())
                println((1..3).toList())
                println((1 until 4).toList())
            }
            """,
                root: root,
                expected: "[1, 2, 3]\ntrue\ntrue\n[-2147483648]\n[2147483646]\ntrue\ntrue\n[1, 2, 3]\n[1, 2, 3]\n",
                mode: .jvmClass,
                classpath: runtime.components(separatedBy: ":"),
                useJarLauncher: false
            )

            let consumer = root.appendingPathComponent("RangeUntilConsumer.java")
            try """
            public final class RangeUntilConsumer {
                public static void main(String[] args) {
                    kotlin.ranges.IntRange range = HelloKt.intRangeUntil();
                    if (range.getStart() != 1 || range.getEndExclusive() != 4 || range.isEmpty()) {
                        throw new AssertionError(range);
                    }
                    System.out.println(range.getStart() + "..<" + range.getEndExclusive());
                }
            }
            """.write(to: consumer, atomically: true, encoding: .utf8)
            let javaCompile = try jvmTool("javac", ["-classpath", artifact + ":" + runtime, "-d", root.path, consumer.path], root: root)
            #expect(javaCompile.exitCode == 0, "\(javaCompile.stderr)")
            let javaExecution = try java(["-cp", root.path + ":" + artifact + ":" + runtime, "RangeUntilConsumer"])
            #expect(javaExecution.exitCode == 0, "\(javaExecution.stderr)")
            #expect(javaExecution.stdout == "1..<4\n")
            #expect(javaExecution.stderr.isEmpty)

            // A stock Kotlin consumer must see primitive members from our
            // produced built-ins metadata, rather than the generic range extension.
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixture = "primitiveRangeMetadata.kt"
            let source = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("primitiveRangeMetadata.out"), encoding: .utf8)
            try source.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let own = try ownStdlibLibrary().path
            let external = root.appendingPathComponent("primitive-ranges.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let run = try java(["-Xverify:all", "-cp", external + ":" + own, "PrimitiveRangeMetadataKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == expected)
        }
    }

    @Test
    func forLoopEvaluatesUserDefinedUntilBeforeIteratingItsRange() throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            try assertJVMOutputInWorkspace(
                """
                package sample

                fun Int.until(ignored: Int): IntRange {
                    println("user until")
                    return 5..6
                }

                fun main() {
                    for (i in 1.until(4)) println(i)
                }
                """,
                root: root,
                expected: "user until\n5\n6\n",
                mode: .jvmClass,
                classpath: runtime.components(separatedBy: ":"),
                mainClass: "sample.HelloKt",
                useJarLauncher: false
            )
        }
    }

    @Test
    func unsignedRangeUntilIsRejectedByJvmBackend() throws {
        try withWorkspace { root in
            let result = try compile("fun main() { println(1u..<4u) }", root: root, mode: .jvmJar)
            #expect(result.0 == 1)
            #expect(result.1.contains {
                $0.code == "KSWIFTK-JVM-0001"
                    && $0.message == "JVM rangeUntil expressions currently require Int operands and IntRange."
            })
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("hello.jar").path))
        }
    }
}
#endif
