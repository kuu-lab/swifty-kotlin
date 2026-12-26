#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionLastMatchingElementResolvesThroughDeclarations() throws {
        let source = """
        class Bag(val items: List<String>) : Iterable<String> {
            override fun iterator(): Iterator<String> = items.iterator()
        }
        fun main() {
            val offset = 1
            val list = listOf(3, 8, 5, 10, 7)
            println(list.lastOrNull { it + offset > 6 && it < 10 })
            println(list.findLast { it % 2 == 0 && it > offset })
            val set = setOf("x", "yy", "zzz")
            println(set.lastOrNull { it.length < 3 })
            println(set.findLast { it.startsWith("y") })
            val items: Iterable<Int> = setOf(4, 5, 6)
            println(items.lastOrNull { it < 6 })
            println(Bag(listOf("p", "q", "r")).findLast { it != "r" })
            val seq = sequenceOf(1, 2, 3, 4)
            println(seq.lastOrNull { it < 3 })
            println(seq.findLast { it % 2 == 1 })
            println(emptyList<Int>().lastOrNull { it > 0 })
            val findLastRef: (List<Int>, (Int) -> Boolean) -> Int? = List<Int>::findLast
            println(findLastRef(list) { it < 8 })
            val lastOrNullRef: (Iterable<Int>, (Int) -> Boolean) -> Int? = Iterable<Int>::lastOrNull
            println(lastOrNullRef(items) { it > 0 })
        }
        """
        try assertJVMOutput(
            source,
            expected: "7\n10\nyy\nyy\n5\nq\n2\n3\nnull\n7\n6\n",
            moduleName: "CollectionLastMatch",
            inputName: "Main.kt",
            mainClass: "MainKt",
            useJarLauncher: false,
            javaOptions: ["-Xverify:all"]
        )
    }
}

extension JVMBackendTests {
    @Test
    func precompiledMutableListIteratorLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let mutableFixture = "mutableListIteratorCoreMetadata.kt"
            let mutableFixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let mutableSource = try String(contentsOf: mutableFixtures.appendingPathComponent(mutableFixture), encoding: .utf8)
            let mutableExpected = try String(contentsOf: mutableFixtures.appendingPathComponent("mutableListIteratorCoreMetadata.out"), encoding: .utf8)
            try mutableSource.write(to: root.appendingPathComponent(mutableFixture), atomically: true, encoding: .utf8)
            let mutableJar = root.appendingPathComponent("mutable-list-iterator-core.jar").path
            let mutableCompilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", stdlib.path, mutableFixture, "-d", mutableJar], root: root)
            try #require(mutableCompilation.exitCode == 0, "\(mutableCompilation.stderr)")
            let mutableRun = try java(["-Xverify:all", "-cp", mutableJar + ":" + stdlib.path, "MutableListIteratorCoreMetadataKt"])
            #expect(mutableRun.exitCode == 0, "\(mutableRun.stderr)")
            #expect(mutableRun.stderr.isEmpty)
            #expect(mutableRun.stdout == mutableExpected)
            let source = """
            class Cursor(source: MutableListIterator<Int>) : MutableListIterator<Int> by source
            class Entry(override val key: Int, private var stored: Int) : MutableMap.MutableEntry<Int, Int> {
                override val value: Int get() = stored
                override fun setValue(newValue: Int): Int {
                    val previous = stored
                    stored = newValue
                    return previous
                }
            }
            fun main() {
                val numbers = java.util.ArrayList<Int>()
                numbers.add(10)
                val cursor = Cursor(numbers.listIterator())
                println(cursor.next())
                cursor.set(20)
                println(numbers[0])
                println(Entry(1, 3).setValue(4))
                println(Cursor::class.java.interfaces.map { it.name }.sorted().joinToString())
                println(Entry::class.java.interfaces.map { it.name }.sorted().joinToString())
            }
            """
            try source.write(to: root.appendingPathComponent("MarkerProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["MarkerProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let args = ["-Xverify:all", "-cp"]
            let reference = try java(args + [app.path + ":" + (try m11Runtime()), "MarkerProbeKt"])
            let run = try java(args + [app.path + ":" + stdlib.path, "MarkerProbeKt"])
            #expect(run.stdout == reference.stdout)
            #expect(run.stdout.contains("kotlin.jvm.internal.markers.KMutableListIterator"))
            #expect(run.stdout.contains("kotlin.jvm.internal.markers.KMutableMap$Entry"))

            let fixture = "listIteratorCoreMetadata.kt"
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("listIteratorCoreMetadata.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let external = root.appendingPathComponent("list-iterator-core.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", stdlib.path, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let ownRun = try java(["-Xverify:all", "-cp", external + ":" + stdlib.path, "ListIteratorCoreMetadataKt"])
            #expect(ownRun.exitCode == 0, "\(ownRun.stderr)")
            #expect(ownRun.stderr.isEmpty)
            #expect(ownRun.stdout == expected)
        }
    }
}
#endif
