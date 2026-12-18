#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func arrayAsIterableLinksAgainstOwnStdlibAndReadsLiveArrayValues() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            fun main() {
                val array = arrayOf<String?>("first", null)
                val iterable = array.asIterable()
                println(iterable is List<*>)
                println(iterable.joinToString(","))
                val iterator = iterable.iterator()
                array[0] = "updated"
                println(iterator.next())
                println(iterable.joinToString(","))
                println(emptyArray<String>().asIterable().iterator().hasNext())
            }
            """
            try source.write(to: root.appendingPathComponent("IterableProbe.kt"), atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["IterableProbe.kt", "-d", artifact.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", artifact.path + ":" + official, "IterableProbeKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let precompiled = try java(["-Xverify:all", "-cp", artifact.path + ":" + own.path, "IterableProbeKt"])
            #expect(precompiled.stdout == reference.stdout)

            try assertJVMOutputInWorkspace(source, root: root, expected: reference.stdout, moduleName: "M22", inputName: "IterableProbe.kt", classpath: [own.path], mainClass: "IterableProbeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func arrayAsListLinksAgainstOwnStdlibAndSharesStorage() throws {
        try runRuntimeParity("""
        fun main() {
            println(emptyArray<String>().asList())
            val array = arrayOf<String?>("first", null)
            val view = array.asList()
            println(view)
            array[0] = "second"
            println(view)
            val mutableView = view as MutableList<String?>
            mutableView[1] = "third"
            println(array[1])
            try {
                mutableView.add("extra")
            } catch (_: UnsupportedOperationException) {
                println("fixed size")
            }
        }
        """, expected: "[]\n[first, null]\n[second, null]\nthird\nfixed size\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test
    func precompiledArrayContainsLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            data class Entry(val key: Int)
            fun main() {
                val entries = arrayOf(Entry(1), null, Entry(2))
                println(Entry(2) in entries)
                println(Entry(3) in entries)
                println(null in entries)
                println(null in emptyArray<Entry?>())
            }
            """
            try source.write(to: root.appendingPathComponent("ArrayProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["ArrayProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "ArrayProbeKt"])
            #expect(run.stdout == "true\nfalse\ntrue\nfalse\n")
        }
    }
}
#endif
