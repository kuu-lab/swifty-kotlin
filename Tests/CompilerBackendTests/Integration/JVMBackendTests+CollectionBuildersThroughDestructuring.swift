#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionBuildersPreserveCompletionReturnsAndEscapedReceiverState(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionBuilderContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionBuilderContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            let own = try ownStdlibLibrary()
            for runtime in [try m11Runtime(), own.path] {
                try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "app.jar" : "classes", mode: mode, classpath: runtime.components(separatedBy: ":"), mainClass: "HelloKt", expected: expected, expectEmptyStderr: true)
            }
        }
    }

    @Test
    func collectionBuilderJavaHelpersAndFrozenViewsMatchKotlin() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionBuilderViews.out"), encoding: .utf8)
        try withWorkspace { root in
            let own = try ownStdlibLibrary()
            _ = try jvmTool("javac", ["-cp", own.path, fixtures.appendingPathComponent("CollectionBuilderViews.java").path, "-d", root.path], root: root)
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + own.path, "CollectionBuilderViews"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionContainsAllUsesCollectionArgumentABI(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            val values: MutableList<Any> = mutableListOf("one", 2)
            println(values.containsAll(listOf<Any>("one", 2)))
            println(values.containsAll(listOf<Any>("missing")))
            println(values.containsAll(emptyList<Any>()))
            val readOnly: Collection<Int> = listOf(3, 5)
            println(readOnly.containsAll(listOf(5)))
            println(readOnly.containsAll(listOf(7)))
        }
        """,
            expected: "true\nfalse\ntrue\ntrue\nfalse\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }

    @Test
    func collectionContainsAllPinsBareFactoryArgumentFromReceiver() throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            val list = listOf(1, 2, 3)
            println(list.containsAll(emptyList()))
            println(list.containsAll(listOf()))
            println(setOf("a").containsAll(emptyList()))
            println(mutableListOf(4).containsAll(listOf(4)))
        }
        """,
            expected: "true\ntrue\ntrue\ntrue\n",
            mode: .jvmClass,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func listAndMapEntryDestructuringUsesBundledComponents(mode: EmitMode) throws {
        let source = """
        fun main() {
            val (a, b, c, d, e) = listOf(1, 2, 3, 4, 5)
            val entry = mapOf("a" to 1).entries.first()
            val (key, value) = entry
            println("$a$b$c$d$e$key$value")
        }
        """
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "hello.jar" : "classes", mode: mode, classpath: [library.path], mainClass: "HelloKt", expected: "12345a1\n", expectEmptyStderr: true)
        }
    }
}
#endif
