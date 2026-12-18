#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mutableCollectionAssignmentsUseMutationAndResolvedReassignment(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("mutableCollectionAssignments.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("mutableCollectionAssignments.out"), encoding: .utf8)
        try withWorkspace { root in
            let fixture = fixtures.deletingLastPathComponent().appendingPathComponent("JVMOwnStdlibInterop/MutableCollectionOracle.java")
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("MutableCollectionOracle.java"))
            _ = try jvmTool("javac", ["-d", root.path, "MutableCollectionOracle.java"], root: root)
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, classpath: [root.path, library.path], useJarLauncher: false, javaOptions: ["-Xverify:all"])
            _ = try jvmTool("kotlinc", ["hello.kt", "-classpath", root.path, "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + root.path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionCompoundAssignmentsRejectReadOnlyValsAndWrongElements(mode: EmitMode) throws {
        let library = try ownStdlibRuntime()
        for (source, diagnostic) in [
            ("fun main() { val values = listOf(1); values += 2 }", "KSWIFTK-SEMA-0014"),
            ("fun main() { val values = mutableListOf(1); values += \"x\" }", "KSWIFTK-TYPE-0001"),
            ("fun main() { mutableListOf(1).addAll(arrayOf(\"x\")) }", "KSWIFTK-TYPE-0001"),
            ("fun main() { mutableListOf(1).removeAll(arrayOf(\"x\")) }", "KSWIFTK-TYPE-0001"),
        ] {
            try withWorkspace { root in
                let result = try compile(source, root: root, mode: mode, classpath: [library.path])
                #expect(result.0 != 0)
                #expect(result.1.contains { $0.severity == .error && $0.code == diagnostic })
                #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
            }
        }
    }

}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mutableListEndOperationsCompileOnJVM(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            fun main() {
                val values = mutableListOf(2, 3)
                values.addFirst(1)
                values.addLast(4)
                println(values)
                println(values.removeFirst())
                println(values.removeLast())
            }
            """, root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledMutableListReverseUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val empty = mutableListOf<String>()
                val single = mutableListOf("one")
                val odd = mutableListOf("one", "two", "three")
                val even = mutableListOf("one", null, "three", "four")
                empty.reverse()
                single.reverse()
                odd.reverse()
                even.reverse()
                println(empty)
                println(single)
                println(odd)
                println(even)
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let official = try java(["-cp", app.path + ":" + m11Runtime(), "ProbeKt"])
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "[]\n[one]\n[three, two, one]\n[four, three, null, one]\n")
            #expect(candidate.stdout == official.stdout)
        }
    }
}
#endif
