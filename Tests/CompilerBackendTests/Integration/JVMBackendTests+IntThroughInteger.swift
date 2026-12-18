#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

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
    @Test(arguments: [EmitMode.jvmClass])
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
