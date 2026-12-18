#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func intDigitToCharExecutesWithKotlinRuntime() throws {
        let runtime = try m11Runtime()
        let runtimeJars = runtime.split(separator: ":").map(String.init)
        let source = """
        fun main() {
            println(7.digitToChar())
            println(10.digitToChar(16))
            println(35.digitToChar(36))
        }
        """

        try withWorkspace { root in
            let bundledResult = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(bundledResult.0 == 0, "\(bundledResult.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path
            let bundledExecution = try java(["-jar", jar])
            #expect(bundledExecution.exitCode == 0)
            #expect(bundledExecution.stdout == "7\nA\nZ\n")
            #expect(bundledExecution.stderr.isEmpty)

            let externalRuntimeResult = try compile(source, root: root, mode: .jvmJar, classpath: runtimeJars)
            try #require(externalRuntimeResult.0 == 0, "\(externalRuntimeResult.1.map(\.message))")
            let externalRuntimeExecution = try java(["-cp", jar + ":" + runtime, "HelloKt"])
            #expect(externalRuntimeExecution.exitCode == 0)
            #expect(externalRuntimeExecution.stdout == bundledExecution.stdout)
            #expect(externalRuntimeExecution.stderr.isEmpty)

            let referenceBuild = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.exitCode == 0)
            #expect(reference.stdout == bundledExecution.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledIntDownToBuildsDescendingProgressions() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val down = 3 downTo 1
                println(down.joinToString())
                println(down.step)
                println((1 downTo 3).isEmpty())
                println((Int.MIN_VALUE downTo Int.MIN_VALUE).iterator().next())
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "3, 2, 1\n-1\ntrue\n-2147483648\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func integerBitOperationsExecuteFromBundledJVMStdlib(mode: EmitMode) throws {
        try withWorkspace { root in
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let source = try String(contentsOf: fixtures.appendingPathComponent("integerBitOperations.kt"), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("integerBitOperations.out"), encoding: .utf8)
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode)
        }
    }
}
#endif
