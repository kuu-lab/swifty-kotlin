#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charDigitToIntNoArgMatchesKotlinStdlibAndBundledRuntime() throws {
        let runtime = try m11Runtime()
        let runtimeJars = runtime.split(separator: ":").map(String.init)
        let source = """
        fun main() {
            println('5'.digitToInt())
            println('f'.digitToInt(16))
            try {
                println('a'.digitToInt())
            } catch (error: IllegalArgumentException) {
                println("invalid digit")
            }
        }
        """
        let expectedOutput = """
        5
        15
        invalid digit

        """

        try withWorkspace { root in
            let jar = root.appendingPathComponent("hello.jar").path
            try assertJVMOutputInWorkspace(source, root: root, expected: expectedOutput, mode: .jvmJar, includeJVMRuntime: true)

            let externalResult = try compile(source, root: root, mode: .jvmJar, classpath: runtimeJars)
            try #require(externalResult.0 == 0, "\(externalResult.1.map(\.message))")
            let externalExecution = try java(["-cp", jar + ":" + runtime, "HelloKt"])
            #expect(externalExecution.stdout == expectedOutput)
            #expect(externalExecution.stderr.isEmpty)

            let referenceBuild = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.stdout == expectedOutput)
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func charDigitToIntOrNullExecutesWithoutExternalKotlinRuntime() throws {
        let runtime = try m11Runtime()
        let runtimeJars = runtime.split(separator: ":").map(String.init)
        let source = """
        fun main() {
            println('z'.digitToIntOrNull())
            println('f'.digitToIntOrNull(16))
            println('g'.digitToIntOrNull(16))
            println('-'.digitToIntOrNull(10))
            try {
                println('5'.digitToIntOrNull(1))
            } catch (error: IllegalArgumentException) {
                println("invalid radix")
            }
        }
        """

        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path
            let bundledExecution = try java(["-jar", jar])
            #expect(bundledExecution.stdout == """
            null
            15
            null
            null
            invalid radix

            """)
            #expect(bundledExecution.stderr.isEmpty)

            let externalRuntimeResult = try compile(source, root: root, mode: .jvmJar, classpath: runtimeJars)
            try #require(externalRuntimeResult.0 == 0, "\(externalRuntimeResult.1.map(\.message))")
            let externalRuntimeExecution = try java(["-cp", jar + ":" + runtime, "HelloKt"])
            #expect(externalRuntimeExecution.stdout == bundledExecution.stdout)
            #expect(externalRuntimeExecution.stderr.isEmpty)

            let referenceBuild = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.stdout == bundledExecution.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func charDigitToIntRadixMatchesKotlinStdlibAndJavaConsumers() throws {
        let runtime = try m11Runtime()
        let runtimeJars = runtime.split(separator: ":").map(String.init)
        let source = """
        fun digitValue(value: Char, radix: Int): Int = value.digitToInt(radix)

        fun printDigit(value: Char, radix: Int) {
            try {
                println(digitValue(value, radix))
            } catch (error: IllegalArgumentException) {
                println("rejected")
            }
        }

        fun main() {
            printDigit('f', 16)
            printDigit('F', 16)
            printDigit('1', 2)
            printDigit('2', 10)
            printDigit('9', 10)
            printDigit('e', 16)
            printDigit('0', 2)
            printDigit('0', 36)
            printDigit('z', 36)
            printDigit('2', 2)
            printDigit('!', 16)
            printDigit('0', 1)
            printDigit('0', 37)
        }
        """

        try withWorkspace { root in
            let jar = root.appendingPathComponent("hello.jar").path
            try assertJVMOutputInWorkspace(
                source,
                root: root,
                expected: """
            15
            15
            1
            2
            9
            14
            0
            0
            35
            rejected
            rejected
            rejected
            rejected

            """, mode: .jvmJar,
                classpath: runtimeJars,
                runtimeClasspath: runtime.components(separatedBy: ":"),
                useJarLauncher: false
            )

            try """
            public final class CharDigitJavaConsumer {
                public static void main(String[] args) {
                    if (HelloKt.digitValue('f', 16) != 15) throw new AssertionError("hex digit");
                    if (HelloKt.digitValue('1', 2) != 1) throw new AssertionError("binary digit");
                    if (HelloKt.digitValue('9', 10) != 9) throw new AssertionError("decimal digit");
                    expectRejected('!', 16);
                    expectRejected('2', 2);
                    expectRejected('0', 1);
                    expectRejected('0', 37);
                    System.out.println("Java consumer passed");
                }

                private static void expectRejected(char value, int radix) {
                    try {
                        HelloKt.digitValue(value, radix);
                    } catch (IllegalArgumentException expected) {
                        return;
                    }
                    throw new AssertionError("Expected IllegalArgumentException");
                }
            }
            """.write(to: root.appendingPathComponent("CharDigitJavaConsumer.java"), atomically: true, encoding: .utf8)
            let javaCompile = try jvmTool("javac", ["-cp", jar + ":" + runtime, "CharDigitJavaConsumer.java"], root: root)
            try #require(javaCompile.exitCode == 0, "\(javaCompile.stderr)")
            let javaExecution = try java(["-cp", root.path + ":" + jar + ":" + runtime, "CharDigitJavaConsumer"])
            #expect(javaExecution.stdout == "Java consumer passed\n")
            #expect(javaExecution.stderr.isEmpty)
        }
    }
}
#endif
