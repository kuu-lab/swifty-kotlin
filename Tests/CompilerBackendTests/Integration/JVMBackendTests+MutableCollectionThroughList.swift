#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func mutableCollectionAssignmentsUseMutationAndResolvedReassignment() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("mutableCollectionAssignments.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("mutableCollectionAssignments.out"), encoding: .utf8)
        try withWorkspace { root in
            let fixture = fixtures.deletingLastPathComponent().appendingPathComponent("JVMOwnStdlibInterop/MutableCollectionOracle.java")
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("MutableCollectionOracle.java"))
            _ = try jvmTool("javac", ["-d", root.path, "MutableCollectionOracle.java"], root: root)
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, classpath: [root.path, library.path], useJarLauncher: false, javaOptions: ["-Xverify:all"])
            _ = try jvmTool("kotlinc", ["hello.kt", "-classpath", root.path, "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + root.path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)

            let indexedFixture = "mutableListIndexedMetadata.kt"
            let indexedSource = try String(contentsOf: fixtures.appendingPathComponent(indexedFixture), encoding: .utf8)
            let indexedExpected = try String(contentsOf: fixtures.appendingPathComponent("mutableListIndexedMetadata.out"), encoding: .utf8)
            try indexedSource.write(to: root.appendingPathComponent(indexedFixture), atomically: true, encoding: .utf8)
            let own = try ownStdlibLibrary().path
            let external = root.appendingPathComponent("mutable-list-indexed.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own, indexedFixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let run = try java(["-Xverify:all", "-cp", external + ":" + own, "MutableListIndexedMetadataKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == indexedExpected)
        }
    }

    @Test
    func collectionCompoundAssignmentsRejectReadOnlyValsAndWrongElements() throws {
        let library = try ownStdlibRuntime()
        for (source, diagnostic) in [
            ("fun main() { val values = listOf(1); values += 2 }", "KSWIFTK-SEMA-0014"),
            ("fun main() { val values = mutableListOf(1); values += \"x\" }", "KSWIFTK-TYPE-0001"),
            ("fun main() { mutableListOf(1).addAll(arrayOf(\"x\")) }", "KSWIFTK-TYPE-0001"),
            ("fun main() { mutableListOf(1).removeAll(arrayOf(\"x\")) }", "KSWIFTK-TYPE-0001"),
        ] {
            try withWorkspace { root in
                let result = try compile(source, root: root, mode: .jvmClass, classpath: [library.path])
                #expect(result.0 != 0)
                #expect(result.1.contains { $0.severity == .error && $0.code == diagnostic })
                #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
            }
        }
    }

}

extension JVMBackendTests {
    @Test
    func mutableListEnhancementsLeaveOrdinaryHidingChecksIntact() throws {
        try assertJVMDiagnostics(
            """
            interface MutableList {
                fun addFirst(element: Int)
                fun removeFirst(): Int
            }
            interface Custom : MutableList {
                fun addFirst(element: Int)
                fun removeFirst(): Int
            }
            interface Parent : kotlin.collections.MutableList<Int> {
                fun removeLast(index: Int): Int
                fun addLast(name: String)
            }
            interface Child : Parent {
                fun removeLast(index: Int): Int
                fun addLast(name: String)
            }
            interface Wrong : kotlin.collections.MutableList<Int> {
                override fun addFirst(name: String)
            }
            fun named(list: kotlin.collections.MutableList<Int>) {
                list.addLast(element = 1)
            }
            """,
            expectedDiagnostics: [
                .error("KSWIFTK-SEMA-OVERRIDE", containing: "'MutableList'", count: 2),
                .error("KSWIFTK-SEMA-OVERRIDE", containing: "'Parent'", count: 2),
                .error("KSWIFTK-SEMA-OVERRIDE-NOTHING", containing: "addFirst"),
                .error("KSWIFTK-SEMA-0002"),
            ],
            forbidICE: true
        )
    }

    @Test
    func mutableListEndOperationsCompileOnJVM() throws {
        try withWorkspace { root in
            let result = try compile("""
            interface Inherited : MutableList<Int>

            fun ends(values: Inherited): Int {
                values.addFirst(4)
                values.addLast(3)
                return 10 * values.removeFirst() + values.removeLast()
            }

            interface Own : MutableList<Int> {
                fun addFirst(element: Int)
                fun addLast(element: Int)
                fun removeFirst(): Int
                fun removeLast(): Int
            }

            interface Overridden : MutableList<Int> {
                override fun addFirst(element: Int)
                override fun addLast(element: Int)
                override fun removeFirst(): Int
                override fun removeLast(): Int
            }

            fun main() {
                val values = mutableListOf(2, 3)
                values.addFirst(1)
                values.addLast(4)
                println(values)
                println(values.removeFirst())
                println(values.removeLast())
            }
            """, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }
}

#endif
