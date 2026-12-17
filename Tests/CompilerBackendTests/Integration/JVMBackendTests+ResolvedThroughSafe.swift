#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func resolvedCompoundAssignmentsPreserveReceiverAndReassignment(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("resolvedCompoundAssignments.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("resolvedCompoundAssignments.out"), encoding: .utf8)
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
    @Test
    func precompiledReadOnlyAsReversedUsesALiveView() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val backing = mutableListOf(1, 2)
                val source: List<Int> = backing
                val reversed = source.asReversed()
                println(reversed.joinToString())
                backing.add(3)
                println(reversed.joinToString())
                println(reversed[1])
                try {
                    println(reversed[3])
                } catch (_: IndexOutOfBoundsException) {
                    println("outside")
                }
            }
            """
            try source.write(to: root.appendingPathComponent("Reverse.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Reverse.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "ReverseKt"])
            #expect(run.stdout == "2, 1\n3, 2, 1\n2\noutside\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func safePropertyAssignmentSkipsRightHandSideForNull() throws {
        let source = """
        class Item(var text: String)
        class Outer(val item: Item?)
        fun value(): String { println("rhs"); return "set" }
        fun outer(item: Item?): Outer { println("receiver"); return Outer(item) }
        fun write(item: Item?) { outer(item).item?.text = value() }
        fun main() {
            write(null)
            val item = Item("start")
            write(item)
            println(item.text)
        }
        """
        try assertJVMOutput(source, expected: "receiver\nreceiver\nrhs\nset\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
