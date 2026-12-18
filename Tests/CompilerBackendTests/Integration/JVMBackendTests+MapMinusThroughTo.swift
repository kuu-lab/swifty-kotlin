#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mapMinusSingletonReadsEntryWithoutHashLookup(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("mapMinusSingletonEntryContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("mapMinusSingletonEntryContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, classpath: [library.path], useJarLauncher: false)
            _ = try jvmTool("kotlinc", ["hello.kt", "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mutableMapPutAllCopiesMappedValues(mode: EmitMode) throws {
        let source = """
        fun submitInteraction(actionContext: Map<String, Any>? = null) {
            val actionContextFinal = mutableMapOf<String, String>()
            actionContextFinal["source"] = "test"
            actionContext?.let {
                actionContextFinal.putAll(it.mapValues { (_, value) -> value.toString() })
            }
            println(actionContextFinal)
        }

        fun main() {
            submitInteraction(mapOf("source" to "override", "count" to 2, "label" to "x"))
            submitInteraction()
        }
        """
        let expected = "{source=override, count=2, label=x}\n{source=test}\n"

        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], name: mode == .jvmJar ? "map-putall.jar" : "map-putall-classes", mode: mode, classpath: runtime.components(separatedBy: ":"), expected: expected, expectEmptyStderr: true)

            _ = try jvmTool(
                "kotlinc",
                ["-cp", runtime, "Main.kt", "-d", "consumer.jar"],
                root: root
            )
            let consumer = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + runtime, "MainKt"])
            #expect(consumer.stdout == expected)
            #expect(consumer.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func mapToListLinksAgainstOwnStdlibAndPreservesEntryOrder() throws {
        try runRuntimeParity("""
        fun main() {
            println(emptyMap<String, Int>().toList())
            val singleton = mapOf<String?, Int?>(Pair(null, null))
            println(singleton.toList())
            val values = linkedMapOf(Pair("second", 2), Pair("first", 1))
            val pairs = values.toList()
            values.put("second", 3)
            println(pairs)
            println(values.toList())
        }
        """, expected: "[]\n[(null, null)]\n[(second, 2), (first, 1)]\n[(second, 3), (first, 1)]\n", mode: .jvmJar)
        
    }
}
#endif
