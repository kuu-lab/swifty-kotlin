#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func listOfNotNullLinksBothOverloadsAgainstOwnStdlib() throws {
        try runRuntimeParity("""
        fun main() {
            val missing: String? = null
            val present: String? = "one"
            println(listOfNotNull(missing))
            println(listOfNotNull(present))
            println(listOfNotNull(missing, "two", present, missing))
            val values: Array<String?> = arrayOf(null, "one", "one", null)
            println(listOfNotNull(*values))
            println(listOfNotNull<String>())
        }
        """, expected: "[]\n[one]\n[two, one]\n[one, one]\n[]\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test
    func listRangeSliceCopiesElementsAndChecksBounds() throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val list = mutableListOf("first", "second", "third")
                val middle = list.slice(1..2)
                list[1] = "changed"
                println(middle)
                println(list.slice(9..8))
                try {
                    list.slice(1..3)
                } catch (e: IndexOutOfBoundsException) {
                    println("bounds")
                }
            }
            """, expected: "[second, third]\n[]\nbounds\n", mode: .jvmJar, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledListRemoveAllSupportsBothAccessPatterns() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val arrays = java.util.Arrays.asList(1, 2, 3)
                println(arrays.removeAll { false })
                for (values in listOf(arrayListOf(1, 2, 3, 2), java.util.LinkedList(listOf(1, 2, 3, 2)))) {
                    println(values.removeAll { it == 2 })
                    println(values)
                }
                println(mutableListOf<Int>().removeAll { error("empty list") })
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "false\ntrue\n[1, 3]\ntrue\n[1, 3]\nfalse\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func unboundLocalExtensionReferenceReceivesExactlyOneReceiver(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                fun String.label(): String = this
                val reference = String::label
                println(reference("O"))
            }
            """, expected: "O\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func localFunctionDefaultParametersDoNotNullCheckDefaultedArguments(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("localFunctionDefaults.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("localFunctionDefaults.out"), encoding: .utf8)
        let library = try ownStdlibRuntime()
        try assertJVMOutput(source, expected: expected, mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func localFunctionsPreserveEnvironmentsRecursionAndNormalReturns(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("localFunctionEnvironmentContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("localFunctionEnvironmentContracts.out"), encoding: .utf8)
        try assertJVMOutput(source, expected: expected, mode: mode, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
