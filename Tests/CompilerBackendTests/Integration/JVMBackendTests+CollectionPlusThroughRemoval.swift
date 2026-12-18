#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4697CollectionPlusAndMinusElementMatchKotlinc(mode: EmitMode) throws {
        try runRuntimeParity("""
        fun setAdder(source: Set<Int>): (Int) -> Set<Int> = source::plusElement
        fun listRemover(source: List<Int>): (Int) -> List<Int> = source::minusElement
        fun sequenceAdder(source: Sequence<Int>): (Int) -> Sequence<Int> = source::plusElement

        inline fun <T> keep(value: T): List<T> = listOf(value)

        fun main() {
            val values: Set<Int?> = setOf(1, null, 2, 3)
            println(values.plusElement(8))
            println(values.plusElement(1))
            println(values.minusElement(null))
            println(values.minusElement(9))
            val nested: Set<List<Int>> = setOf(listOf(1))
            println(nested.plusElement(listOf(2, 3)))
            val list: List<Int> = listOf(1, 2, 1)
            println(list.plusElement(4))
            println(list.minusElement(1))
            val iterable: Iterable<String> = listOf("a", "b")
            println(iterable.plusElement("c"))
            println(iterable.minusElement("a"))
            val collection: Collection<Int> = listOf(5)
            println(collection.plusElement(6))
            val lists: List<List<Int>> = listOf(listOf(1))
            println(lists.plusElement(listOf(2)))
            println(sequenceOf(1, 2).plusElement(3).toList())
            println(arrayOf("x").plusElement("y").toList())
            println(setAdder(setOf(1))(2))
            println(listRemover(listOf(1, 2))(1))
            println(sequenceAdder(sequenceOf(7))(8).toList())
            val callbacks = emptyList<() -> Int>().plusElement({ 42 })
            println(callbacks[0]())
            val labels = emptySet<() -> String>().plusElement { "set" }
            println(labels.first()())
            println(keep { 7 }[0]())
        }
        """, expected: "[1, null, 2, 3, 8]\n[1, null, 2, 3]\n[1, 2, 3]\n[1, null, 2, 3]\n[[1], [2, 3]]\n[1, 2, 1, 4]\n[2, 1]\n[a, b, c]\n[b]\n[5, 6]\n[[1], [2]]\n[1, 2, 3]\n[x, y]\n[1, 2]\n[2]\n[7, 8]\n42\nset\n7\n", mode: mode)
        
    }
}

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
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionRemovalPreservesBulkEvaluationAndJDKMembership(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalEvaluationContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalEvaluationContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            let fixture = fixtures.deletingLastPathComponent().appendingPathComponent("JVMOwnStdlibInterop/RemovalMembershipLists.java")
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("RemovalMembershipLists.java"))
            _ = try jvmTool("javac", ["-d", root.path, "RemovalMembershipLists.java"], root: root)
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, classpath: [root.path, library.path], useJarLauncher: false, javaOptions: ["-Xverify:all"])
            _ = try jvmTool("kotlinc", ["hello.kt", "-classpath", root.path, "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + root.path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionRemovalPreservesMembershipOfSetOperands(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalMembershipContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionRemovalMembershipContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            let fixture = fixtures.deletingLastPathComponent().appendingPathComponent("JVMOwnStdlibInterop/CaseInsensitiveSets.java")
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("CaseInsensitiveSets.java"))
            _ = try jvmTool("javac", ["-d", root.path, "CaseInsensitiveSets.java"], root: root)
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, classpath: [root.path, library.path], useJarLauncher: false, javaOptions: ["-Xverify:all"])
            _ = try jvmTool("kotlinc", ["hello.kt", "-classpath", root.path, "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + root.path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}
#endif
