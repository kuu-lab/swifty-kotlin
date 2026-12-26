#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func apkZipTreatsEntryArgumentsAsLiteralPaths() {
        let entries = ["metadata/config[1].txt", "-notes.txt"]
        #expect(AndroidPackaging.apkZipArguments(archive: "/tmp/app.apk", entries: entries, store: false)
            == ["-q", "-nw", "/tmp/app.apk", "--"] + entries)
        #expect(AndroidPackaging.apkZipArguments(archive: "/tmp/app.apk", entries: entries, store: true)
            == ["-q", "-nw", "-0", "/tmp/app.apk", "--"] + entries)
    }
}

extension JVMBackendTests {
    @Test
    func abstractListConcreteMembersDoNotRemainAbstract() throws {
        try assertJVMOutput(
            """
            class Singleton : AbstractList<Int>() {
                override val size: Int get() = 1
                override fun get(index: Int): Int = 42
            }
            fun main() { println(Singleton()[0]) }
            """,
            expected: "42\n", mode: .jvmJar,
            moduleName: "AbstractListCompleteness",
            inputName: "abstractList.kt",
            includeJVMRuntime: true
        )
    }

    @Test
    func genuinelyMissingAbstractListAncestorMemberStillErrors() throws {
        try assertJVMDiagnostics(
            """
        abstract class RequiredBase {
            abstract fun required(): Int
        }
        class Missing : RequiredBase()
        fun main() {}
        """,
            code: "KSWIFTK-SEMA-ABSTRACT",
            messageContains: "'required'"
        )
    }
}

extension JVMBackendTests {
    @Test
    func abstractListSupportsPrecompiledKotlinSubclasses() throws {
        let source = """
            private class Items(private val elements: List<String?>) : AbstractList<String?>() {
                override val size: Int get() = elements.size
                override fun get(index: Int): String? = elements[index]
            }

            fun main() {
                val elements = listOf("a", null, "a", "b")
                val items = Items(elements)
                val list: List<String?> = items
                println(list.size)
                println(list == elements)
                println(list.hashCode() == elements.hashCode())
                println(list.indexOf(null))
                println(list.lastIndexOf("a"))
                println(list.subList(1, 3))
                val cursor = items.listIterator(2)
                println(cursor.next())
                println(cursor.previous())
                println(cursor.previous())
                val erased: Any = list
                println(erased is MutableList<*>)
                val array = arrayOf("a", null, "a")
                println(array.indexOf(null))
                println(array.lastIndexOf("a"))
                println(array.indexOf("missing"))
            }
            """
        try assertOwnStdlibOutput(source, expected: "4\ntrue\ntrue\n1\n2\n[null, a]\na\na\nnull\nfalse\n1\n2\n-1\n", checkPrecompiledKotlinConsumer: true)
        try withWorkspace { root in
            let fixture = "listSubListCoreMetadata.kt"
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("listSubListCoreMetadata.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let own = try ownStdlibLibrary().path
            let external = root.appendingPathComponent("list-sublist-core.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let run = try java(["-Xverify:all", "-cp", external + ":" + own, "ListSubListCoreMetadataKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == expected)
        }
    }
}
#endif
