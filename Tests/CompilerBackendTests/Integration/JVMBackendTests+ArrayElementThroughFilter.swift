#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledArrayElementAccessLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val values = arrayOf(null, "last")
                println(values.firstOrNull())
                println(values.lastOrNull())
                println(values.first())
                println(values.last())
                println(values.getOrNull(-1))
                println(floatArrayOf(-0.0f, 2.0f).firstOrNull())
                println(floatArrayOf(1.0f, 2.0f).last())
                println(floatArrayOf().lastOrNull())
                println(intArrayOf(5).first())
                println(intArrayOf().getOrNull(0))
                println(intArrayOf(9, 2, 5).min())
                println(intArrayOf(9, 2, 5).max())
                println(intArrayOf().minOrNull())
                println(floatArrayOf(0f, -0f).min())
                println(floatArrayOf(-0f, 0f).max())
                println(floatArrayOf(2f, Float.NaN).min())
                try {
                    emptyArray<String>().first()
                } catch (error: NoSuchElementException) {
                    println(error.message)
                }
            }
            """
            try source.write(to: root.appendingPathComponent("Elements.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Elements.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let args = ["-Xverify:all", "-cp"]
            let reference = try java(args + [app.path + ":" + (try m11Runtime()), "ElementsKt"])
            let run = try java(args + [app.path + ":" + stdlib.path, "ElementsKt"])
            #expect(run.stdout == reference.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func arrayExtremaMatchKotlinc(mode: EmitMode) throws {
        try runRuntimeParity("""
        private fun <T : Comparable<T>> minimum(values: Array<out T>): T? = values.minOrNull()

        fun main() {
            println(emptyArray<Int>().minOrNull())
            println(emptyArray<Int>().maxOrNull())
            val sortedCandidate = arrayOf(3, -2, 1)
            println(minimum(sortedCandidate))
            println(sortedCandidate.maxOrNull())
            println(arrayOf("pear", "apple", "plum").minOrNull())
            println(arrayOf("pear", "apple", "plum").maxOrNull())
            println(intArrayOf().minOrNull())
            println(intArrayOf().maxOrNull())
            val ints = intArrayOf(9, -2, 5)
            println(ints.minOrNull())
            println(ints.maxOrNull())
            println(arrayOf(2.0f, Float.NaN).minOrNull())
            println(arrayOf(Float.NaN, 2.0f).maxOrNull())
            println(arrayOf(0.0, -0.0).minOrNull())
            println(arrayOf(-0.0, 0.0).maxOrNull())
        }
        """, expected: "null\nnull\n-2\n3\napple\nplum\nnull\nnull\n-2\n9\nNaN\nNaN\n-0.0\n0.0\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test
    func precompiledArrayFilterNotNullPreservesNonNullElements() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                println(arrayOf(null, "one", null, "one", "two").filterNotNull())
                println(arrayOf<Int?>(null, 0, 2, null).filterNotNull())
                println(arrayOfNulls<String>(2).filterNotNull())
                println(emptyArray<String?>().filterNotNull())
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "[one, one, two]\n[0, 2]\n[]\n[]\n")
        }
    }
}
#endif
