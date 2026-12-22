#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionPredicateIndicesMatchTraversalAndFailure() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3, 2)
            val iterable: Iterable<Int> = values
            println(values.indexOfFirst { it == 2 })
            println(values.indexOfLast { it == 2 })
            println(values.indexOfFirst { it == 5 })
            println(iterable.indexOfFirst { it > 2 })
            println(iterable.indexOfLast { it == 2 })
            val empty: List<Int> = java.util.ArrayList<Int>()
            println(empty.indexOfLast { true })
        }
        """
        try assertJVMOutput(source, expected: "1\n3\n-1\n2\n3\n-1\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func collectionRemovalPreservesBulkEvaluationAndJDKMembership() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalEvaluationContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalEvaluationContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            let fixture = fixtures.deletingLastPathComponent().appendingPathComponent("JVMOwnStdlibInterop/RemovalMembershipLists.java")
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("RemovalMembershipLists.java"))
            _ = try jvmTool("javac", ["-d", root.path, "RemovalMembershipLists.java"], root: root)
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, classpath: [root.path, library.path], useJarLauncher: false, javaOptions: ["-Xverify:all"])
            _ = try jvmTool("kotlinc", ["hello.kt", "-classpath", root.path, "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + root.path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func collectionRemovalPreservesMembershipOfSetOperands() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalMembershipContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalMembershipContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            let fixture = fixtures.deletingLastPathComponent().appendingPathComponent("JVMOwnStdlibInterop/CaseInsensitiveSets.java")
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("CaseInsensitiveSets.java"))
            _ = try jvmTool("javac", ["-d", root.path, "CaseInsensitiveSets.java"], root: root)
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, classpath: [root.path, library.path], useJarLauncher: false, javaOptions: ["-Xverify:all"])
            _ = try jvmTool("kotlinc", ["hello.kt", "-classpath", root.path, "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + root.path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}
#endif
