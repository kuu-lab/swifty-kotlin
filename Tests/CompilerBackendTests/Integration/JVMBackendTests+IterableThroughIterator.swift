#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func iterableMapToInfersDestinationAndKeepsItsIdentity() throws {
        let own = try ownStdlibLibrary()
        let source = """
        data class Reminder(val id: String)
        fun main() {
            val reminders = listOf(Reminder("one"), Reminder("two"), Reminder("one"))
            val inferred = reminders.mapTo(mutableSetOf()) { it.id }
            println(inferred.joinToString())
            val destination = mutableListOf<CharSequence>("start")
            val returned = reminders.mapTo(destination) { it.id }
            println(returned === destination)
            println(returned.joinToString())
        }
        """
        try assertJVMOutput(source, expected: "one, two\ntrue\nstart, one, two, one\n", moduleName: "M22", inputName: "Main.kt", classpath: [own.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func iterablePredicatesMatchKotlinStdlib(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("iterablePredicates.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("iterablePredicates.out"), encoding: .utf8)
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledIterableRemoveAllUsesMutableIterator() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val values = mutableListOf(1, 2, 3, 2, 4)
                val iterable: MutableIterable<Int> = values
                println(iterable.removeAll { it % 2 == 0 })
                println(values)
                println(iterable.removeAll { false })
                println(values)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "true\n[1, 3]\nfalse\n[1, 3]\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func iteratorCursorContractsUseRepositoryStdlib(mode: EmitMode) throws {
        try repositoryStdlibRuntimeRegression(name: "iteratorForUsesCursor", mode: mode)
    }
}
#endif
