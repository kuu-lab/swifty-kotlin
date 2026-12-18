#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmArrayFindReturnsFirstMatchAndStopsInvokingPredicate() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel { BLOG, VIDEO, PODCAST }
        fun main() {
            var calls = 0
            println(Channel.values().find { calls += 1; it == Channel.VIDEO })
            println(calls)
            println(Channel.values().find { false })
            println(emptyArray<Channel>().find { error("Called on an empty array") })
            println(arrayOf<String?>(null, "next").find { it != null })
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\n2\nnull\nnull\nnext\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func arrayOfArraysFlattenLinksAgainstOwnStdlib() throws {
        try runRuntimeParity("""
        fun main() {
            println(arrayOf(arrayOf(1, 2), arrayOf(3)).flatten())
            println(arrayOf(arrayOf(1), arrayOf(2, 3), arrayOf(4, 5, 6)).flatten())
            println(arrayOf(arrayOf("a", "b"), arrayOf("c")).flatten())
            println(arrayOf<Array<Int>>().flatten())
            println(arrayOf(arrayOf<Int>(), arrayOf(1)).flatten())
            println(arrayOf(arrayOf(1, 2), arrayOf<Int>(), arrayOf(3)).flatten())
        }
        """, expected: "[1, 2, 3]\n[1, 2, 3, 4, 5, 6]\n[a, b, c]\n[]\n[1]\n[1, 2, 3]\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test
    func precompiledArrayIteratorUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val source = arrayOf<String?>("first", null)
                val iterator = source.iterator()
                source[0] = "updated"
                println(iterator.hasNext())
                println(iterator.next())
                println(iterator.next())
                println(iterator.hasNext())
                repeat(2) {
                    try {
                        iterator.next()
                    } catch (error: NoSuchElementException) {
                        println(error.javaClass.simpleName)
                    }
                }
                println(emptyArray<String>().iterator().hasNext())
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let bytecode = try javap(["-c", "-cp", app.path, "ProbeKt"])
            #expect(bytecode.stdout.contains("kotlin/jvm/internal/ArrayIteratorKt.iterator"))
            let official = try java(["-cp", app.path + ":" + m11Runtime(), "ProbeKt"])
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "true\nupdated\nnull\nfalse\nNoSuchElementException\nNoSuchElementException\nfalse\n")
            #expect(candidate.stdout == official.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledArrayLastIndexLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                println(longArrayOf(4L, 5L).lastIndex)
                println(longArrayOf().lastIndex)
                println(floatArrayOf(1f, 2f, 3f).lastIndex)
                println(floatArrayOf().lastIndex)
            }
            """
            try source.write(to: root.appendingPathComponent("Indices.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Indices.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "IndicesKt"])
            #expect(run.stdout == "1\n-1\n2\n-1\n")
        }
    }
}
#endif
